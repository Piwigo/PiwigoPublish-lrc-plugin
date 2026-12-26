--[[

    pwAPI.lua

    lua functions to accss the Piwigo Web API
    see https://github.com/Piwigo/Piwigo/wiki/Piwigo-Web-API

    Copyright (C) 2026 Fiona Boston <fiona@fbphotography.uk>.

    This file is part of PiwigoPublish

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation; either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <http://www.gnu.org/licenses/>.
]]

local pwAPI = {}

-- ==========================================================
-- C O N S T A N T S
-- ==========================================================

local MOD = "pwAPI"
local API_BASE_PATH = '/ws.php?format=json'
local HTTP_TIMEOUT_DEFAULT = 5
local HTTP_TIMEOUT_UPLOAD = 15
local DEVICE_ID_STRING = 'Piwigo Publish API Functions'

local SUCCESS_STATUS_GET = 200
local SUCCESS_STATUS_POST = { [200] = true, [201] = true }
local SUCCESS_STATUS_CUSTOM = { [200] = true, [201] = true, [204] = true }

local API_METHODS_PWVERSION = {
    ["pwg.images.getList"] = 17
}


-- ==========================================================
-- L O C A L   F U N C T I O N S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - -
local function anonymiseHeaders(headers)
    local copy = {}
    for i, header in ipairs(headers or {}) do
        copy[i] = {}
        for key, value in pairs(header) do
            copy[i][key] = value
        end
        if type(header.field) == "string"
            and header.field:lower() == "x-piwigo-api" then
            copy[i].value = "****"
        end
    end
    return copy
end

-- - - - - - - - - - - - - - - - - - - - - - -
local function checkApiVersion(method, version)
    local requiredVersion = API_METHODS_PWVERSION[method]
    if requiredVersion and version < requiredVersion then
        return false, string.format("API method '%s' requires Piwigo version %d or higher", method, requiredVersion)
    end
    return true, nil
end


-- - - - - - - - - - - - - - - - - - - - - - - -
local function _utc_iso_now()
    return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _random_boundary()
    return "piwigoPublish" .. tostring(math.random(100000, 999999))
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function urlEncode(str)
    -- urlencode a string

    if str then
        str = string.gsub(str, "\n", "\r\n")
        str = string.gsub(str, "([^%w _%%%-%.~])",
            function(c) return string.format("%%%02X", string.byte(c)) end)
        str = string.gsub(str, " ", "+")
    end
    return str
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function buildGet(url, params)
    -- Helper to build GET URL with params
    local encoded = {}
    for k, param in pairs(params) do
        local name = urlEncode(param.name) or ""
        local value = urlEncode(param.value) or ""
        table.insert(encoded, name .. "=" .. value)
    end
    return url .. "&" .. table.concat(encoded, "&")
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function buildPost(params)
    -- Helper to build urlencoded POST params
    local post = {}
    for k, v in pairs(params) do
        table.insert(post, k .. "=" .. urlEncode(v))
    end
    return table.concat(post, "&")
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function buildPostBodyFromParams(params)
    -- Helper to build urlencoded POST params
    -- take param table with name value pairs and return urlencoded string

    local parts = {}
    for _, pair in ipairs(params) do
        local name  = urlEncode(pair.name or "")
        local value = urlEncode(pair.value or "")
        table.insert(parts, string.format("%s=%s", name, value))
    end
    return table.concat(parts, "&")
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _decodeTolerant(httpBody)
    -- Try to decode JSON, tolerating stray output (e.g. PHP notices/warnings) before
    -- or after the payload. Returns decoded table, or nil; second return is the
    -- discarded noise (prefix, suffix) when recovery was needed.
    local function tryDecode(s)
        local ok, val = pcall(JSON.decode, JSON, s)
        if ok and type(val) == "table" then
            return val
        end
        return nil
    end

    -- Normal case: clean JSON, no change in behaviour
    local decoded = tryDecode(httpBody)
    if decoded then return decoded, nil end

    -- Recovery: find a '{"' after leading noise, trim anything after the last '}'
    local searchFrom = 1
    for _ = 1, 10 do -- bounded, so a pathological body can't loop for long
        local start = string.find(httpBody, '{"', searchFrom, true)
        if not start then break end

        local candidate = string.sub(httpBody, start)
        local lastBrace = candidate:match(".*()}")
        if lastBrace then
            candidate = string.sub(candidate, 1, lastBrace)
            decoded = tryDecode(candidate)
            if decoded then
                return decoded, {
                    prefix = string.sub(httpBody, 1, start - 1),
                    suffix = string.sub(httpBody, start + #candidate),
                }
            end
        end
        searchFrom = start + 1
    end

    return nil, nil
end

-- ==========================================================
-- R E S P O N S E   H A N D L I N G
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _errorResult(message, code)
    return { status = "error", errorMessage = message, response = nil, code = code }
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _headersForLog(headers)
    -- copy of the request headers with the API key masked, so it never reaches the log
    local masked = {}
    for i, header in ipairs(headers or {}) do
        if type(header) == "table" and type(header.field) == "string"
            and string.upper(header.field) == "X-PIWIGO-API" then
            masked[i] = { field = header.field, value = "***" }
        else
            masked[i] = header
        end
    end
    return masked
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _decodeResult(fnName, url, params, headers, httpBody, httpHeaders, successStatusSet)
    -- shared JSON/status decoding for get/post/postMultipart replies
    local statusCode = httpHeaders and httpHeaders.status or nil

    if not httpBody then
        log:info(MOD .. "." .. fnName .. " - url: " .. url)
        log:info(MOD .. "." .. fnName .. " - params: " .. utils.serialiseVar(params))
        log:info(MOD .. "." .. fnName .. " - headers: " .. utils.serialiseVar(httpHeaders))
        return _errorResult("No response body received", statusCode)
    end

    if not statusCode or not successStatusSet[statusCode] then
        log:info(MOD .. "." .. fnName .. " - url: " .. url)
        log:info(MOD .. "." .. fnName .. " - params: " .. utils.serialiseVar(params))
        log:info(MOD .. "." .. fnName .. " - httpBody: " .. utils.serialiseVar(httpBody))
        return _errorResult(string.format("HTTP error %s", tostring(statusCode)), statusCode)
    end

    -- local decoded = JSON:decode(httpBody)
    local decoded, noise = _decodeTolerant(httpBody)

    if not decoded then
        log:info(MOD .. "." .. fnName .. " - url: " .. url)
        log:info(MOD .. "." .. fnName .. " - httpBody: " .. utils.serialiseVar(httpBody))
        local hint = ""
        if string.sub(httpBody, 1, 1) == "<" then
            hint = " (the server returned HTML/PHP output instead of JSON - check the PHP error display settings and error log on the Piwigo host)"
        end
        return _errorResult("Failed to parse JSON" .. hint .. ": " .. utils.serialiseVar(httpBody), statusCode)
        -- return _errorResult("Failed to parse JSON: " .. utils.serialiseVar(httpBody), statusCode)
    end

    -- log any non-JSON noise detected by _decodeTolerant
    if noise then
        log:info(MOD .. "." .. fnName .. " - WARNING: non-JSON output from server ignored: "
            .. utils.serialiseVar(string.sub(noise.prefix .. noise.suffix, 1, 500)))
    end

    if decoded.stat == "fail" or decoded.status == "fail" then
        log:info(MOD .. "." .. fnName .. " - url: " .. url)
        log:info(MOD .. "." .. fnName .. " - params: " .. utils.serialiseVar(params))
        log:info(MOD .. "." .. fnName .. " - headers: " .. utils.serialiseVar(headers))
        log:info(MOD .. "." .. fnName .. " - body: " .. utils.serialiseVar(httpBody))
        log:info(MOD .. "." .. fnName .. " - httpHeaders: " .. utils.serialiseVar(httpHeaders))
        log:info(MOD .. "." .. fnName .. " - decoded: " .. utils.serialiseVar(decoded))
        return { status = "error", errorMessage = (decoded.err or "") .. " - " .. (decoded.message or ""), response = decoded, code = statusCode, JSON_noise = noise }
    end

    return { status = "ok", errorMessage = nil, response = decoded, code = statusCode, JSON_noise = noise }
end

-- ==========================================================
-- H T T P   F U N C T I O N S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
local function http_get(url, params, headers)
    local getUrl = buildGet(url, params)

    local httpBody, httpHeaders = LrHttp.get(getUrl, headers, HTTP_TIMEOUT_DEFAULT)

    local decodedResult = _decodeResult("http_get", getUrl, params, headers, httpBody, httpHeaders, SUCCESS_STATUS_POST)

    return decodedResult
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function http_post(url, params, headers)
    local body = buildPostBodyFromParams(params)

    local httpBody, httpHeaders = LrHttp.post(url, body, headers, "POST", HTTP_TIMEOUT_DEFAULT)

    local decodedResult = _decodeResult("http_post", url, params, headers, httpBody, httpHeaders, SUCCESS_STATUS_POST)

    return decodedResult
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function http_postMultipart(url, params, headers)
    local httpBody, httpHeaders = LrHttp.postMultipart(url, params, headers, HTTP_TIMEOUT_UPLOAD)

    local decodedResult = _decodeResult("http_postMultipart", url, params, headers, httpBody, httpHeaders, SUCCESS_STATUS_POST)

    return decodedResult
end

-- ==========================================================
-- R E Q U E S T   D I S P A T C H
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _headers(apikey, http_method)
    local headers = {
        { field = "X-PIWIGO-API", value = apikey },
        { field = "Accept",       value = "application/json" }
    }
    if http_method == "POST" then
        table.insert(headers, { field = "Content-Type", value = "application/x-www-form-urlencoded" })
    end
    return headers
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _wsUrl(host)
    return host .. API_BASE_PATH
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _withMethod(endpoint, params)
    -- Piwigo dispatches on a "method" param rather than the URL path
    local merged = { { name = "method", value = endpoint } }
    for _, p in ipairs(params or {}) do
        table.insert(merged, p)
    end
    return merged
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _call(http_method, host, apikey, endpoint, params)
    -- shared url/header/param plumbing for every non-upload API endpoint
    if host == nil or host == "" then
        return _errorResult("Host is not specified", nil)
    end
    if apikey == nil or apikey == "" then
        return _errorResult("API key is not specified", nil)
    end
    local url = _wsUrl(host)
    local fullParams = _withMethod(endpoint, params)
    local headers = _headers(apikey, http_method)

    if http_method == "GET" then
        return http_get(url, fullParams, headers)
    elseif http_method == "POST" then
        return http_post(url, fullParams, headers)
    end

    return _errorResult("Unsupported http method: " .. tostring(http_method), nil)
end

-- - - - - - - - - - - - - - - - - - - - - - - -
local function _callMultipart(host, apikey, endpoint, params)
    -- shared plumbing for file-upload endpoints (e.g. pwg.images.addSimple)
    if host == nil or host == "" then
        return _errorResult("Host is not specified", nil)
    end
    if apikey == nil or apikey == "" then
        return _errorResult("API key is not specified", nil)
    end
    local url = _wsUrl(host)
    local fullParams = _withMethod(endpoint, params)
    local headers = _headers(apikey, "POST-MULTIPART")

    return http_postMultipart(url, fullParams, headers)
end


-- ==========================================================
-- A P I  -  C A T E G O R I E S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.categories_add(host, apikey, params)
    -- Implementation for adding a category via the Piwigo API
    local endpoint = "pwg.categories.add"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.categories_delete(host, apikey, params)
    -- Implementation for deleting a category via the Piwigo API
    local endpoint = "pwg.categories.delete"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.categories_getAdminList(host, apikey, params)
    -- Implementation for retrieving categories via the Piwigo API
    local endpoint = "pwg.categories.getAdminList"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.categories_getImages(host, apikey, params)
    -- Implementation for retrieving the list of categories via the Piwigo API
    local endpoint = "pwg.categories.getImages"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.categories_setInfo(host, apikey, params)
    -- Implementation for setting category information via the Piwigo API
    local endpoint = "pwg.categories.setInfo"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.categories_move(host, apikey, params)
    -- Implementation for moving the parent of a category via the Piwigo API
    local endpoint = "pwg.categories.move"
    local http_method = "POST"

    local response = _call(http_method, host, apikey, endpoint, params)

    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.categories_setRank(host, apikey, params)
    -- Implementation for setting the rank of a category_id via the Piwigo API
    local endpoint = "pwg.categories.setRank"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.categories_setRepresentative(host, apikey, params)
    -- Implementation for setting the representative photo of a category via the Piwigo API
    local endpoint = "pwg.categories.setRepresentative"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  G R O U P S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.groups_add(host, apikey, params)
    -- Implementation for adding a group via the Piwigo API
    local endpoint = "pwg.groups.add"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.groups_addUser(host, apikey, params)
    -- Implementation for adding a user to a group via the Piwigo API
    local endpoint = "pwg.groups.addUser"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.groups_delete(host, apikey, params)
    -- Implementation for deleting a group via the Piwigo API
    local endpoint = "pwg.groups.delete"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.groups_deleteUser(host, apikey, params)
    -- Implementation for removing a user from a group via the Piwigo API
    local endpoint = "pwg.groups.deleteUser"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.groups_getList(host, apikey, params)
    -- Implementation for retrieving the list of groups via the Piwigo API
    local endpoint = "pwg.groups.getList"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.groups_setInfo(host, apikey, params)
    -- Implementation for setting group information via the Piwigo API
    local endpoint = "pwg.groups.setInfo"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  I M A G E S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_addComment(host, apikey, params)
    -- Implementation for adding a comment to an image via the Piwigo API
    local endpoint = "pwg.images.addComment"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_addSimple(host, apikey, params)
    -- Implementation for adding image via the Piwigo API - params must include the "image" file entry
    local endpoint = "pwg.images.addSimple"
    local response = _callMultipart(host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_delete(host, apikey, params)
    -- Implementation for deleting an image via the Piwigo API
    local endpoint = "pwg.images.delete"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_getInfo(host, apikey, params)
    -- Implementation for retrieving image information via the Piwigo API
    local endpoint = "pwg.images.getInfo"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_getList(host, apikey, params)
    -- Implementation for retrieving the list of images via the Piwigo API

    local endpoint = "pwg.images.getList"

    -- Piwigo v17 and above support this API method
    local ok, err = checkApiVersion(endpoint, 17)
    if not ok then
        local response = _errorResult(err, 0)
        return response
    end

    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_setCategory(host, apikey, params)
    -- Implementation for setting the category of an image via the Piwigo API
    local endpoint = "pwg.images.setCategory"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_setInfo(host, apikey, params)
    -- Implementation for setting image information via the Piwigo API
    local endpoint = "pwg.images.setInfo"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_setRank(host, apikey, params)
    -- Implementation for setting the rank of an image via the Piwigo API
    local endpoint = "pwg.images.setRank"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.images_uploadCompleted(host, apikey, params)
    -- Implementation for marking an image upload as completed via the Piwigo API
    local endpoint = "pwg.images.uploadCompleted"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  P L U G I N S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.plugins_getList(host, apikey, params)
    -- Implementation for retrieving the list of plugins via the Piwigo API
    local endpoint = "pwg.plugins.getList"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  S E S S I O N
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.session_getStatus(host, apikey, params)
    -- Implementation for retrieving the session status via the Piwigo API
    local endpoint = "pwg.session.getStatus"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  T A G S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.tags_add(host, apikey, params)
    -- Implementation for adding a tag via the Piwigo API
    local endpoint = "pwg.tags.add"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.tags_getAdminList(host, apikey, params)
    -- Implementation for retrieving the list of tags via the Piwigo API
    local endpoint = "pwg.tags.getAdminList"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.tags_getImages(host, apikey, params)
    -- Implementation for retrieving the list of tags via the Piwigo API
    local endpoint = "pwg.tags.getImages"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  U S E R   C O M M E N T S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.user_comments_delete(host, apikey, params)
    -- Implementation for deleting a user comment via the Piwigo API
    local endpoint = "pwg.user_comments.delete"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.user_comments_getList(host, apikey, params)
    -- Implementation for retrieving the list of user comments via the Piwigo API
    local endpoint = "pwg.user_comments.getList"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.user_comments_validate(host, apikey, params)
    -- Implementation for validating a user comment via the Piwigo API
    local endpoint = "pwg.user_comments.validate"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  U S E R S
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_add(host, apikey, params)
    -- Implementation for adding a user via the Piwigo API
    local endpoint = "pwg.users.add"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_delete(host, apikey, params)
    -- Implementation for deleting a user via the Piwigo API
    local endpoint = "pwg.users.delete"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_generatePasswordLink(host, apikey, params)
    -- Implementation for generating a password link for a user via the Piwigo API
    local endpoint = "pwg.users.generatePasswordLink"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_getAuthKey(host, apikey, params)
    -- Implementation for getting an auth key for a user via the Piwigo API
    local endpoint = "pwg.users.getAuthKey"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_getList(host, apikey, params)
    -- Implementation for retrieving the list of users via the Piwigo API
    local endpoint = "pwg.users.getList"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_setInfo(host, apikey, params)
    -- Implementation for setting user information via the Piwigo API
    local endpoint = "pwg.users.setInfo"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_setMainUser(host, apikey, params)
    -- Implementation for setting the main user (owner) via the Piwigo API
    local endpoint = "pwg.users.setMainUser"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_setMyInfo(host, apikey, params)
    -- Implementation for setting the current user's information via the Piwigo API
    local endpoint = "pwg.users.setMyInfo"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_favorites_add(host, apikey, params)
    -- Implementation for adding a photo to the current user's favorites via the Piwigo API
    local endpoint = "pwg.users.favorites.add"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_favorites_getList(host, apikey, params)
    -- Implementation for retrieving the list of the current user's favorite photos via the Piwigo API
    local endpoint = "pwg.users.favorites.getList"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.users_favorites_remove(host, apikey, params)
    -- Implementation for removing a photo from the current user's favorites via the Piwigo API
    local endpoint = "pwg.users.favorites.remove"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  O T H E R
-- ==========================================================

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.getInfos(host, apikey, params)
    -- Implementation for retrieving general information from the Piwigo API
    local endpoint = "pwg.getInfos"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.getVersion(host, apikey, params)
    -- Implementation for retrieving the Piwigo version from the Piwigo API
    local endpoint = "pwg.getVersion"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- A P I  -  C O M P A N I O N   P L U G I N
-- ==========================================================
-- API endpoints provided by the companion plugin

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.companion_categories_setSortOrder(host, apikey, params)
    -- Implementation for setting the sort order of categories via the Piwigo API
    local endpoint = "pwg.piwigopublish.categories.setSortOrder"
    local http_method = "POST"
    log:info("Calling _call with HTTP method: " .. http_method .. ", host: " .. host .. ", apikey: " .. apikey .. ", endpoint: " .. endpoint .. ", params: " .. tostring(params))
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.companion_video_getConfig(host, apikey, params)
    -- Implementation for retrieving the companion plugin configuration via the Piwigo API
    local endpoint = "pwg.piwigopublish.video.getConfig"
    local http_method = "GET"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- - - - - - - - - - - - - - - - - - - - - - - -
function pwAPI.companion_video_enableSupport(host, apikey, params)
    -- Implementation for enabling video support via the companion plugin in the Piwigo API
    local endpoint = "pwg.piwigopublish.video.enableSupport"
    local http_method = "POST"
    local response = _call(http_method, host, apikey, endpoint, params)
    return response
end

-- ==========================================================
-- E N D   O F   F I L E
-- ==========================================================
return pwAPI
