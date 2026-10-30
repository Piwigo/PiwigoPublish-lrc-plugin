--[[

    utils.lua - generic utility functions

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


local utils = {}

-- ==========================================================
-- L O C A L   F U N C T I O N S
-- ==========================================================



-- ==========================================================
-- G L O B A L   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function utils.normaliseId(id)
    -- Normalise IDs for consistent comparison
    if id == nil then return nil end
    return tostring(id)
end

-- ==========================================================
function utils.getFileMd5(fName)
    -- return md5 sum of file fName
    local f = io.open(fName, "rb")
    if not f then
        return nil, "Unable to open file: " .. fName
    end
    local content = f:read("*all")
    f:close()
    if not content then
        return nil, "Unable to read file: " .. fName
    end
    log:info("DEBUG getFileMd5 - file: " .. fName .. ", size: " .. tostring(#content) .. " bytes")
    local md5sum = LrMD5.digest(content)

    return md5sum, "MD5 calculated successfully"
end

-- ==========================================================
function utils.anonymisePropertyTable(propertyTable)
    -- return copy of property table with sensitive data removed (for logging etc)
    if type(propertyTable) ~= "table" then
        return propertyTable
    end

    local redactedKeys = {
        userpw = true,
        username = true,
        host = true,
        pwurl = true,
        cookieheader = true,
        sessioncookie = true,
        token = true,
        cookies = true,
        pwp_username = true,
        pwp_apikey = true,
    }

    local droppedKeys = {
        tagtable = true,
        _tagindex = true,
    }

    local visited = {}

    local function anonymiseValue(value)
        if type(value) ~= "table" then
            return value
        end
        if visited[value] then
            return visited[value]
        end

        local copy = {}
        visited[value] = copy

        for k, v in pairs(value) do
            local keyName = type(k) == "string" and string.lower(k) or nil
            if keyName and droppedKeys[keyName] then
                copy[k] = nil
            elseif keyName and redactedKeys[keyName] then
                copy[k] = "****"
            else
                copy[k] = anonymiseValue(v)
            end
        end

        return copy
    end

    return anonymiseValue(propertyTable)
end

-- ==========================================================
function utils.anonymiseRenditionParams(renditionParams)
    -- return copy of renditionParams with sensitive data removed (for logging etc)
    if type(renditionParams) ~= "table" then
        return renditionParams
    end

    local visited = {}

    local function deepCopy(value)
        if type(value) ~= "table" then
            return value
        end
        if visited[value] then
            return visited[value]
        end

        local copy = {}
        visited[value] = copy
        for k, v in pairs(value) do
            copy[k] = deepCopy(v)
        end
        return copy
    end

    local rpCopy = deepCopy(renditionParams)

    if type(rpCopy.exportContext) == "table" and type(rpCopy.exportContext.propertyTable) == "table" then
        rpCopy.exportContext.propertyTable = utils.anonymisePropertyTable(rpCopy.exportContext.propertyTable)
    end

    if type(rpCopy.propertyTable) == "table" then
        rpCopy.propertyTable = utils.anonymisePropertyTable(rpCopy.propertyTable)
    end

    return rpCopy
end

-- ==========================================================
function utils.stripHtml(s)
    -- Strip HTML tags from string
    if not s or s == "" then return s end
    -- Strip all HTML tags
    s = s:gsub("<[^>]+>", "")
    -- Decode common HTML entities
    s = s:gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub(
        "&#39;", "'")
    -- Linearize: replace newlines/carriage returns with a single space
    s = s:gsub("[\r\n]+", " ")
    -- Collapse multiple spaces
    s = s:gsub("  +", " ")
    -- Trim
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

-- ==========================================================
function utils.serialiseVar(value, indent)
    -- serialises an unknown variable
    indent = indent or ""
    local t = type(value)

    if t == "table" then
        local parts = {}
        table.insert(parts, "{\n")
        local nextIndent = indent .. "  "
        for k, v in pairs(value) do
            local key
            if type(k) == "string" then
                key = string.format("%q", k)
            else
                key = tostring(k)
            end
            table.insert(parts, nextIndent .. "[" .. key .. "] = " .. utils.serialiseVar(v, nextIndent) .. ",\n")
        end
        table.insert(parts, indent .. "}")
        return table.concat(parts)
    elseif t == "string" then
        return string.format("%q", value)
    else
        return tostring(value)
    end
end

-- ==========================================================
function utils.uuid()
    -- create uuid in form xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx
    local template = 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'
    return string.gsub(template, '[xy]', function(c)
        local v = (c == 'x') and math.random(0, 0xf) or math.random(8, 0xb)
        return string.format('%x', v)
    end)
end

-- ==========================================================
function utils.extractNumber(inStr)
    -- Extract first number (integer or decimal, optional sign) from a string

    local num = string.match(inStr, "[-+]?%d+%.?%d*")
    if num then
        return tonumber(num)
    end
    return nil -- no number found
end

-- ==========================================================
-- Convert input value to a positive number; return nil if missing/invalid/non-positive.
function utils.toPositiveNumber(value)
    local n = tonumber(value)
    if n and n > 0 then
        return n
    end
    return nil
end

-- ==========================================================
-- Lightroom can pass property tables wrapped as { ["< contents >"] = {...} }.
-- Return effective settings table plus the original owner table.
function utils.getEffectivePropertyTable(propertyTable)
    if type(propertyTable) == "table" and type(propertyTable["< contents >"]) == "table" then
        return propertyTable["< contents >"], propertyTable
    end
    return propertyTable, propertyTable
end

-- ==========================================================
function utils.dumpPropertyTableToDesktop(tableToDump, collectionSettings, context)
    local desktopDir = LrPathUtils.getStandardFilePath('desktop')
    local debugDir = LrPathUtils.child(desktopDir, "PiwigoPublishDebug")

    if not debugDir or debugDir == "" then
        log:warn("Unable to resolve Desktop path for propertyTable dump")
        return
    end

    LrFileUtils.createAllDirectories(debugDir)

    local timestamp = os.date("%Y%m%d-%H%M%S")
    local dumpPath = LrPathUtils.child(debugDir, "PiwigoPublish-propertyTable-" .. timestamp .. ".lua")

    local dumpText = "-- PiwigoPublish propertyTable debug dump\n" ..
        "-- Generated: " .. os.date("%Y-%m-%d %H:%M:%S") .. "\n" ..
        "-- Context: " .. (context or "runCustomRenderForCollection") .. "\n\n" ..
        "collectionSettings = " .. utils.serialiseVar(collectionSettings) .. "\n\n" ..
        "propertyTable = " .. utils.serialiseVar(tableToDump) .. "\n"

    local file, err = io.open(dumpPath, "w")
    if not file then
        log:warn("Failed to write propertyTable dump file: " .. tostring(err))
        return
    end

    file:write(dumpText)
    file:close()
    log:info("propertyTable dump written to: " .. dumpPath)
end

-- ==========================================================
function utils.reverseTable(t)
    local reversed = {}
    for i = #t, 1, -1 do
        reversed[#reversed + 1] = t[i]
    end
    return reversed
end

-- ==========================================================
function utils.dmsToDecimal(deg, min, sec, hemi)
    -- convert DMS (degrees, minutes, seconds + direction) to decimal degrees
    local decimal = tonumber(deg) + tonumber(min) / 60
    if sec and sec ~= "" then
        decimal = decimal + tonumber(sec) / 3600
    end
    if hemi == "S" or hemi == "W" then
        decimal = -decimal
    end
    return decimal
end

-- ==========================================================
function utils.parseSingleGPS(coordStr)
    -- Try parsing a single coordinate (works for DMS or DM)
    local deg, min, sec, hemi = string.match(coordStr, "(%d+)°(%d+)'([%d%.]+)\"%s*([NSEW])")
    if deg then
        return utils.dmsToDecimal(deg, min, sec, hemi)
    end

    local deg2, min2, hemi2 = string.match(coordStr, "(%d+)°([%d%.]+)'%s*([NSEW])")
    if deg2 then
        return utils.dmsToDecimal(deg2, min2, nil, hemi2)
    end

    return nil -- not matched
end

-- ==========================================================
function utils.parseGPS(coordStr)
    -- parse a coordinate string like: 51°13'31.9379" N 3°38'5.0159" W
    -- Split into two parts (latitude + longitude)
    local latStr, lonStr = string.match(coordStr, "^(.-)%s+([%d°'\"%sNSEW%.]+)$")
    if not latStr or not lonStr then
        return nil, nil, "Invalid coordinate format"
    end

    local lat = utils.parseSingleGPS(latStr)
    local lon = utils.parseSingleGPS(lonStr)

    return lat, lon
end

-- ==========================================================
function utils.timeStamp(dateStrISO)
    if not dateStrISO or dateStrISO == "" then
        return nil
    end
    -- check for ISO
    if dateStrISO:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$") then
        local year, month, day, hour, min, sec = dateStrISO:match("(%d+)%-(%d+)%-(%d+) (%d+):(%d+):(%d+)")
        local timestamp = os.time({
            year  = year,
            month = month,
            day   = day,
            hour  = tonumber(hour),
            min   = tonumber(min),
            sec   = tonumber(sec),
        })
        return timestamp
    end
    return nil
end

-- ==========================================================
function utils.formattedToISO(dateStr)
    if not dateStr or dateStr == "" then
        return nil
    end
    -- check for ISO
    if dateStr:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$") then
        return dateStr
    end
    -- Convert Lightroom-formatted date/time (with optional fractional seconds)
    local t = utils.normaliseDateTime(dateStr)
    if not t then
        return nil
    end


    -- Format as YYYY-MM-DD HH:MM
    return LrDate.formatShortDateTime(t, "%Y-%m-%d %H:%M")
end

-- ==========================================================
function utils.normaliseDateTime(dateStr)
    if not dateStr or dateStr == "" then
        return nil
    end

    -- Try to match: MM/DD/YYYY HH:MM[:SS][.fff]
    local month, day, year, hour, min = dateStr:match(
        "(%d%d)/(%d%d)/(%d%d%d%d)%s+(%d%d):(%d%d)"
    )

    if month and day and year and hour and min then
        return string.format("%04d-%02d-%02d %02d:%02d",
            tonumber(year), tonumber(month), tonumber(day),
            tonumber(hour), tonumber(min))
    end

    -- If match fails, try DD/MM/YYYY or other common formats as needed
    return nil
end

-- ==========================================================
function utils.findNode(xmlNode, nodeName)
    -- iteratively find nodeName in xmlNode

    if xmlNode:name() == nodeName then
        return xmlNode
    end

    for i = 1, xmlNode:childCount() do
        local child = xmlNode:childAtIndex(i)
        if child:type() == "element" then
            local found = utils.findNode(child, nodeName)
            if found then return found end
        end
    end
    return nil
end

-- ==========================================================
function utils.fileExists(fName)
    local f = io.open(fName, "r")
    if f then
        io.close(f)
        return true
    end
    return false
end

-- ==========================================================
function utils.stringtoTable(inString, delim)
    -- create table based on passed in delimited string
    local rtnTable = {}

    for substr in string.gmatch(inString, "[^" .. delim .. "]*") do
        if substr ~= nil and string.len(substr) > 0 then
            table.insert(rtnTable, substr)
        end
    end

    return rtnTable
end

-- ==========================================================
function utils.tabletoString(inTable, delim)
    local rtnString = ""
    for ss, value in pairs(inTable) do
        if rtnString == "" then
            rtnString = value
        else
            rtnString = rtnString .. delim .. value
        end
    end

    return rtnString
end

-- ==========================================================
function utils.tagParse(tag)
    -- parse hierarchical tag structure (delimted by |) into table of individual elements
    local tag_table = {}
    for line in (tag .. "|"):gmatch("([^|]*)|") do
        table.insert(tag_table, line)
    end
    return tag_table
end

-- ==========================================================
function utils.handleError(logMsg, userErrorMsg)
    -- function to log errors and throw user errors
    if not logMsg then
        logMsg = "Unknown error occurred"
    end
    if not userErrorMsg then
        userErrorMsg = logMsg
    end
    log:error(logMsg)
    LrDialogs.showError(userErrorMsg)
end

-- ==========================================================
function utils.cutApiKey(key)
    -- replace characters of private string with elipsis
    return string.sub(key, 1, 20) .. '...'
end

-- ==========================================================
function utils.clean_spaces(text)
    --removes spaces from the front and back of passed in text
    text = string.gsub(text, "^%s*", "")
    text = string.gsub(text, "%s*$", "")
    return text
end

-- ==========================================================
function utils.nilOrEmpty(val)
    -- check if val is nil or empty

    if val == nil then
        return true
    end
    if type(val) == "string" and val == "" then
        return true
    end
    if type(val) == "table" then
        -- Check if table has any elements (non-empty)
        for _ in pairs(val) do
            return false
        end
        return true
    end
    return false
end

-- ==========================================================
function utils.nonEmpty(v)
    return (v ~= nil and v ~= "") and v or nil
end

-- ==========================================================
function utils.findCat(allCats, findID)
    -- return cat from allCats based on cat id
    local foundCat = {}
    for jj, thisCat in pairs(allCats) do
        if thisCat.id == findID then
            foundCat = thisCat
            break
        end
    end

    return foundCat
end

-- ==========================================================
function utils.buildCategoryPath(cat, allCats)
    -- Given a leaf category `cat` and the full list `allCats`,
    -- return a table representing the ordered path of category objects
    -- from root → leaf, each entry being { id, name, nb_categories }

    local path = {}

    -- cat.uppercats might look like "1,3,5"
    local upper = cat.uppercats
    if not upper or upper == "" then
        return { {
            id = cat.id,
            name = cat.name,
            nb_categories = cat.nb_categories
        } }
    end

    -- Split by comma
    for idStr in string.gmatch(upper, "([^,]+)") do
        local idNum = tonumber(idStr)
        -- Find the matching category in allCats
        for _, c in ipairs(allCats) do
            if tonumber(c.id) == idNum then
                table.insert(path, {
                    id = c.id,
                    name = c.name,
                    nb_categories = c.nb_categories
                })
                break
            end
        end
    end

    return path
end

-- ==========================================================
function utils.GetKWHierarchy(kwHierarchy, thisKeyword, pos)
    -- build hierarchical list of parent keywords
    -- returns table of keywords with leaf node at pos 1 and each parent in subsequent positions
    kwHierarchy[pos] = thisKeyword
    if thisKeyword:getParent() == nil then
        return kwHierarchy
    end
    pos = pos + 1
    return (utils.GetKWHierarchy(kwHierarchy, thisKeyword:getParent(), pos))
end

---- ==========================================================
function utils.GetKWfromHeirarchy(LrKeywords, kwStructure, logger)
    -- returns keyword from lowest element of hierarchical kwStructure (in form level1|level2|level3 ...)

    -- spilt kwStructure into individual elements
    local kwTable = utils.tagParse(kwStructure)
    local thisKW = nil
    local lastKWName = kwTable[#kwTable]
    if kwTable then
        for kk, kwName in ipairs(kwTable) do
            if thisKW then
                if thisKW:getName() == lastKWName then
                    return thisKW
                else
                    thisKW = utils.GetLrKeyword(thisKW:getChildren(), kwName)
                end
            else
                thisKW = utils.GetLrKeyword(LrKeywords, kwName)
            end
        end
    end
    return thisKW
end

-- ==========================================================
function utils.GetLrKeyword(LrKeywords, keywordName)
    -- recursive function to return keyword with name matching keywordName
    for _, thisKeyword in ipairs(LrKeywords) do
        if thisKeyword:getName() == keywordName then
            return thisKeyword
        end
        -- Recursively search children
        local childMatch = utils.GetLrKeyword(thisKeyword:getChildren(), keywordName)
        if childMatch then
            return childMatch
        end
    end
    return nil
end

-- ==========================================================
function utils.checkKw(thisPhoto, searchKw)
    -- does image contain keyword - returns keyword  or nil
    -- searchKw is string containing keyword to search for

    local kwHierarchy = {}
    local thisKwName = ""

    -- searchKw may be hierarchical - so split into each level
    local searchKwTable = utils.tagParse(searchKw)
    local searchKwLevels = #searchKwTable
    local foundKW = nil -- return the keyword we find in this variable
    local stopSearch = false
    for ii, thisKeyword in ipairs(thisPhoto:getRawMetadata("keywords")) do
        -- thisKeyword is leaf node
        -- now need to build full hierarchical structure for thiskeyword
        kwHierarchy = {}
        kwHierarchy = utils.GetKWHierarchy(kwHierarchy, thisKeyword, 1)
        local thisKwLevels = #kwHierarchy
        for kk, kwLevel in ipairs(kwHierarchy) do
            local kwLevelName = kwLevel:getName()
            --log:info("Level " .. kk .. " is " .. kwLevelName)
            if not stopSearch then
                if kwLevelName == searchKwTable[1] then
                    -- if we're looking for hierarchical kw need to check other levels for match aswell
                    if searchKwLevels > 1 then
                        if thisKwLevels >= searchKwLevels then
                            local foundHKW = true
                            for hh = 2, searchKwLevels do
                                if searchKwTable[hh] ~= kwHierarchy[kk - hh + 1]:getName() then
                                    foundHKW = false
                                end
                            end
                            if foundHKW then
                                foundKW = thisKeyword
                                stopSearch = true
                            end
                        end
                    else
                        foundKW = thisKeyword
                        stopSearch = true
                    end
                end
            end
        end
    end
    return foundKW
end

-- ==========================================================
function utils.checkTagUnique(tag, tagTable)
    -- look for string (tag) in table of strings(tags) and return true if found

    for tt, thisTag in pairs(tagTable) do
        if thisTag == tag then
            return false
        end
    end
    return true
end

-- ==========================================================
function utils.normaliseWord(word)
    -- Normalise Name for consistent comparison
    -- handles accents etc
    local accentMap = {
        ["à"] = "a",
        ["á"] = "a",
        ["â"] = "a",
        ["ã"] = "a",
        ["ä"] = "a",
        ["å"] = "a",
        ["À"] = "a",
        ["Á"] = "a",
        ["Â"] = "a",
        ["Ã"] = "a",
        ["Ä"] = "a",
        ["Å"] = "a",

        ["è"] = "e",
        ["é"] = "e",
        ["ê"] = "e",
        ["ë"] = "e",
        ["È"] = "e",
        ["É"] = "e",
        ["Ê"] = "e",
        ["Ë"] = "e",

        ["ì"] = "i",
        ["í"] = "i",
        ["î"] = "i",
        ["ï"] = "i",
        ["Ì"] = "i",
        ["Í"] = "i",
        ["Î"] = "i",
        ["Ï"] = "i",

        ["ò"] = "o",
        ["ó"] = "o",
        ["ô"] = "o",
        ["õ"] = "o",
        ["ö"] = "o",
        ["Ò"] = "o",
        ["Ó"] = "o",
        ["Ô"] = "o",
        ["Õ"] = "o",
        ["Ö"] = "o",

        ["ù"] = "u",
        ["ú"] = "u",
        ["û"] = "u",
        ["ü"] = "u",
        ["Ù"] = "u",
        ["Ú"] = "u",
        ["Û"] = "u",
        ["Ü"] = "u",

        ["ý"] = "y",
        ["ÿ"] = "y",
        ["Ý"] = "y",

        ["ç"] = "c",
        ["Ç"] = "c",
        ["ñ"] = "n",
        ["Ñ"] = "n",

        ["œ"] = "oe",
        ["Œ"] = "oe",
        ["æ"] = "ae",
        ["Æ"] = "ae",
    }

    if not word or word == "" then
        return ""
    end

    -- lowercase first
    word = word:lower()

    -- replace accented characters
    word = word:gsub("[%z\1-\127\194-\244][\128-\191]*", function(c)
        return accentMap[c] or c
    end)

    -- normalize whitespace
    word = word:gsub("%s+", " ")
    word = word:gsub("^%s+", ""):gsub("%s+$", "")

    return word
end

-- ************************************************
function utils.makePathKey(name)
    -- trim
    name = name:gsub("^%s+", ""):gsub("%s+$", "")

    -- normalize internal whitespace
    name = name:gsub("%s+", " ")

    -- replace path separator with lookalike or token
    name = name:gsub("/", "∕") -- second / is a U+2215 division slash

    return name
end

-- ==========================================================
function utils.mergeSplitCookies(headers)
    -- fix issue where LrHttp splits headers on commas, breaking some date values in cookies

    local merged = {}
    local lastWasCookie = false

    for _, h in ipairs(headers or {}) do
        if h.field:lower() == "set-cookie" then
            if lastWasCookie and h.value:match("^%s*%d%d%s") then
                -- This looks like a continuation of an Expires date (e.g. "Thu, 01 Jan 1970...")
                merged[#merged].value = merged[#merged].value .. ", " .. h.value
            else
                table.insert(merged, { field = h.field, value = h.value })
            end
            lastWasCookie = true
        else
            lastWasCookie = false
        end
    end

    return merged
end

-- ==========================================================
function utils.extract_cookies(raw)
    -- Helper function to parse Set-Cookie headers into "key=value" pairs

    local cookies = {}
    -- Split by comma to separate multiple Set-Cookie headers
    for _, cookieStr in ipairs(raw) do
        -- A cookie string looks like: "SESSIONID=abc123; Path=/; HttpOnly"
        local firstPart = cookieStr:match("^[^;]+") -- take only before first ";"
        if firstPart then
            local k, v = firstPart:match("^%s*([^=]+)=(.*)$")
            if k and v then
                cookies[k] = v
            end
        end
    end
    return cookies
end

-- ==========================================================
function utils.getLogfilePath(filename)
    -- get logfile path based on os and version

    local macPath14 = LrPathUtils.getStandardFilePath('home') .. "/Library/Logs/Adobe/Lightroom/LrClassicLogs/"
    local winPath14 = LrPathUtils.getStandardFilePath('home') ..
        "\\AppData\\Local\\Adobe\\Lightroom\\Logs\\LrClassicLogs\\"
    local macPathOld = LrPathUtils.getStandardFilePath('documents') .. "/LrClassicLogs/"
    local winPathOld = LrPathUtils.getStandardFilePath('documents') .. "\\LrClassicLogs\\"

    local lightroomVersion = LrApplication.versionTable()

    if lightroomVersion.major >= 14 then
        if MAC_ENV then
            return macPath14 .. filename
        else
            return winPath14 .. filename
        end
    else
        if MAC_ENV then
            return macPathOld .. filename
        else
            return winPathOld .. filename
        end
    end
end

-- ==========================================================
function utils.withWriteAccess(catalog, actionName, fn, opts)
    --- Run an action under catalog write access, with timeout and retry.
    -- @param catalog   LrCatalog
    -- @param actionName string  Shown in Lightroom's undo history
    -- @param fn        function  The work to do (must be safe to re-run)
    -- @param opts      table (optional)
    --     timeout   seconds to wait per attempt (default 10)
    --     retries   number of extra attempts after the first (default 2)
    --     delay     seconds to sleep between attempts (default 1)
    --     raise     if true, throw an error on failure instead of returning false
    -- @return true if the action executed, otherwise false, reason
    opts          = opts or {}
    local timeout = opts.timeout or 10
    local retries = opts.retries or 2
    local delay   = opts.delay or 1

    local lastResult
    for attempt = 1, retries + 1 do
        local ok, result = pcall(function()
            return catalog:withWriteAccessDo(actionName, fn, { timeout = timeout })
        end)

        if not ok then
            -- fn (or the call itself) threw: not a contention problem, don't retry
            local msg = "Error during '" .. actionName .. "': " .. tostring(result)
            if opts.raise then error(msg, 0) end
            return false, msg
        end

        if result == "executed" then
            return true
        end

        lastResult = result
        if attempt <= retries then
            LrTasks.sleep(delay)
        end
    end

    local msg = string.format(
        "Could not obtain catalog write access for '%s' after %d attempt(s) (last result: %s)",
        actionName, retries + 1, tostring(lastResult))
    if opts.raise then error(msg, 0) end
    return false, msg
end

-- ==========================================================
return utils
