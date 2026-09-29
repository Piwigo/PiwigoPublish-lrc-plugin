--[[

    PiwigoAPI.lua

    lua functions to accss the Piwigo Web API
    see https://github.com/Piwigo/Piwigo/wiki/Piwigo-Web-API

    Copyright (C) 2024 Fiona Boston <fiona@fbphotography.uk>.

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
local PiwigoAPI = {}

-- *************************************************
-- L O C A L   F U N C T I O N S
-- *************************************************














-- *************************************************
-- G L O B A L   F U N C T I O N S
-- *************************************************





-- *************************************************
function PiwigoAPI.httpPostMultiPart(propertyTable, params)
    -- generic function to call LrHttp.PostMultiPart
    -- LrHttp.postMultipart( url, content, headers, timeout, callbackFn, suppressFormData )
    local postResponse = {}
    local postHeaders = {}
    local sendHeaders = {
        field = "Cookie",
        value = propertyTable.SessionCookie
    }

    local httpResponse, httpHeaders = LrHttp.postMultipart(propertyTable.pwurl, params, {
        headers = sendHeaders
        --{
        --    field = "Cookie",
        --value = propertyTable.cookies
        --    value = propertyTable.SessionCookie
        --}
    })

    local body
    if httpResponse then
        body = JSON:decode(httpResponse)
    end
    if httpHeaders then
        postHeaders.status = httpHeaders.status
        postHeaders.statusDesc = (httpHeaders and (httpHeaders.statusDes or httpHeaders.statusDesc)) or ""
    end
    if not body then
        log:info("PiwigoAPI.httpPostMultiPart - params\n" .. utils.serialiseVar(params))
        log:info("PiwigoAPI.httpPostMultiPart - sendHeaders\n" .. utils.serialiseVar(sendHeaders))
        log:info("PiwigoAPI.httpPostMultiPart - httpResponse \n" .. utils.serialiseVar(httpResponse))
        log:info("PiwigoAPI.httpPostMultiPart - httpHeaders \n" .. utils.serialiseVar(httpHeaders))
        postResponse.status = false
        postResponse.statusMsg = postHeaders.status .. " - " .. postHeaders.statusDesc
        return postResponse
    end
    if httpHeaders.status == 201 or httpHeaders.status == 200 then
        if body.stat == "ok" then
            postResponse.status = true
            postResponse.statusMsg = ""
        else
            log:info("PiwigoAPI.httpPostMultiPart - params\n" .. utils.serialiseVar(params))
            log:info("PiwigoAPI.httpPostMultiPart - sendHeaders\n" .. utils.serialiseVar(sendHeaders))
            log:info("PiwigoAPI.httpPostMultiPart - httpResponse \n" .. utils.serialiseVar(httpResponse))
            log:info("PiwigoAPI.httpPostMultiPart - httpHeaders \n" .. utils.serialiseVar(httpHeaders))
            postResponse.status = false
            postResponse.statusMsg = body.message or ""
        end
    else
        log:info("PiwigoAPI.httpPostMultiPart - params\n" .. utils.serialiseVar(params))
        log:info("PiwigoAPI.httpPostMultiPart - sendHeaders\n" .. utils.serialiseVar(sendHeaders))
        log:info("PiwigoAPI.httpPostMultiPart - httpResponse \n" .. utils.serialiseVar(httpResponse))
        log:info("PiwigoAPI.httpPostMultiPart - httpHeaders \n" .. utils.serialiseVar(httpHeaders))
        postResponse.status = false
        postResponse.statusMsg = body.message or ""
    end
    return postResponse
end

-- *************************************************
function PiwigoAPI.createHeaders(propertyTable)
    return { {
        field = 'pwg_token',
        value = propertyTable.token
    }, {
        field = 'Accept',
        value = 'application/json'
    }, {
        field = 'Content-Type',
        value = 'application/json'
    } }
end

-- *************************************************
function PiwigoAPI.createHeadersForMultipart(propertyTable)
    return { {
        field = 'pwg_token',
        value = propertyTable.token
    }, {
        field = 'Accept',
        value = 'application/json'
    } }
end

-- *************************************************
function PiwigoAPI.createHeadersForMultipartPut(propertyTable, boundary, length)
    return { {
        field = 'pwg_token',
        value = propertyTable.token
    }, {
        field = 'Accept',
        value = 'application/json'
    }, {
        field = 'Content-Type',
        value = 'multipart/form-data;boundary="' .. boundary .. '"'
    }, {
        field = 'Content-Length',
        value = length
    } }
end

-- *************************************************
local function extractPluginsFromResponse(response)
    if not response or response.status ~= "ok" or not response.response or not response.response.result then
        return nil
    end

    local responseResult = response.response.result
    if type(responseResult) ~= "table" then
        return nil
    end
    if responseResult.plugins and type(responseResult.plugins) == "table" then
        return responseResult.plugins
    end
    if #responseResult > 0 then
        return responseResult
    end
    return nil
end

-- *************************************************
local function ensureWsUrlFromHost(effectivePT, originalPT)
    if not effectivePT then
        return false
    end
    if not utils.nilOrEmpty(effectivePT.pwurl) then
        return true
    end
    if utils.nilOrEmpty(effectivePT.host) then
        return false
    end

    effectivePT.pwurl = tostring(effectivePT.host) .. "/ws.php?format=json"
    if originalPT and originalPT ~= effectivePT then
        originalPT.pwurl = effectivePT.pwurl
    end
    log:info("PiwigoAPI.ensureWsUrlFromHost - reconstructed pwurl from host")
    return true
end




-- *************************************************
return PiwigoAPI
