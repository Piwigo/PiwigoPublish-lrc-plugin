--[[

    pwFunctions.lua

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

local pwFunctions = {}

-- ==========================================================
-- L O C A L   F U N C T I O N S
-- ==========================================================


-- ==========================================================
local function safeGetMetadata(lrPhoto, key, mdType)
    -- return the metadata value for the given key and type, or key if not available


    local value = key
    if lrPhoto == nil then
        return value
    end

    if key == nil then
        return value
    end

    if mdType == nil then
        return value
    end
    if mdType == "F" then
        value = lrPhoto:getFormattedMetadata(key)
        return value
    end
    if mdType == "R" then
        value = lrPhoto:getRawMetadata(key)
        return value
    end

    return value
end

-- ==========================================================
-- G L O B A L   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.pwBusyMessage(callingFunction, displayFunction)
    -- display Piwigo Busy message
    LrDialogs.message("Piwigo Publisher is busy. Please try " .. displayFunction .. " later.")
end

-- ==========================================================
function pwFunctions.extractPwImageIdFromUrl(url, expectedHost)
    -- Extracts the Piwigo image_id from a URL like "http://host/picture.php?/822/..."
    -- Verifies that the URL matches the expected host
    if not url or url == "" then return nil end
    if expectedHost and not url:find(expectedHost, 1, true) then return nil end

    local imageId = url:match("picture%.php%?/(%d+)")
    return imageId
end


-- ==========================================================
-- K E Y W O R D S   &   M E T A D A T A   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.getValidMetadataTokens()
    -- returns tables of valid formatted and raw metadata tokens for use in templates
    local formattedTokenTable = {

        -- Formatted metadata tokens
        -- Keywords
        keywordTags = true,
        keywordTagsForExport = true,

        -- File info
        fileName = true,
        preservedFileName = true,
        copyName = true,
        folderName = true,
        fileSize = true,
        fileType = true,

        -- Rating & labels
        rating = true,
        label = true,
        -- Descriptive
        title = true,
        caption = true,

        -- Dimensions
        dimensions = true,
        croppedDimensions = true,

        -- Exposure
        exposure = true,
        shutterSpeed = true,
        aperture = true,
        brightnessValue = true,
        exposureBias = true,
        flash = true,
        exposureProgram = true,
        meteringMode = true,
        isoSpeedRating = true,
        focalLength = true,
        focalLength35mm = true,
        lens = true,
        subjectDistance = true,

        -- Dates
        dateTimeOriginal = true,
        dateTimeDigitized = true,
        dateTime = true,
        -- Camera
        cameraMake = true,
        cameraModel = true,
        cameraSerialNumber = true,

        -- Creator / software
        artist = true,
        software = true,

        -- GPS
        gps = true,
        gpsAltitude = true,

        -- IPTC creator fields
        creator = true,
        creatorJobTitle = true,
        creatorAddress = true,
        creatorCity = true,
        creatorStateProvince = true,
        creatorPostalCode = true,
        creatorCountry = true,
        creatorPhone = true,
        creatorEmail = true,
        creatorUrl = true,

        -- IPTC content
        headline = true,
        iptcSubjectCode = true,
        descriptionWriter = true,
        iptcCategory = true,
        iptcOtherCategories = true,
        dateCreated = true,
        intellectualGenre = true,
        scene = true,

        -- Location shown
        location = true,
        city = true,
        stateProvince = true,
        country = true,
        isoCountryCode = true,

        -- Rights / usage
        jobIdentifier = true,
        instructions = true,
        provider = true,
        source = true,
        copyright = true,
        copyrightState = true,
        rightsUsageTerms = true,
        copyrightInfoUrl = true,

        -- People / events
        personShown = true,
        nameOfOrgShown = true,
        codeOfOrgShown = true,
        event = true,

        -- Locations (tables)
        locationCreated = true,
        locationShown = true,

        -- Artwork / objects
        artworksShown = true,

        -- Model release
        additionalModelInfo = true,
        modelAge = true,
        minorModelAge = true,
        modelReleaseStatus = true,
        modelReleaseID = true,

        -- Image supplier / registry
        imageSupplier = true,
        imageSupplierImageId = true,
        registryId = true,

        -- Image sizing
        maxAvailWidth = true,
        maxAvailHeight = true,

        -- Source & creators
        sourceType = true,
        imageCreator = true,

        -- Rights / licensing (PLUS)
        copyrightOwner = true,
        licensor = true,
        propertyReleaseID = true,
        propertyReleaseStatus = true,

        -- Identifiers
        digImageGUID = true,
        plusVersion = true,

        gpsImgDirection = true,

        altTextAccessibility = true,
        extDescrAccessibility = true,
    }
    local rawTokenTable = {
        -- Raw metadata tokens
        -- Core (SDK ≤ 1.x)
        fileSize = true,
        rating = true,
        dimensions = true,
        croppedDimensions = true,
        shutterSpeed = true,
        aperture = true,
        exposureBias = true,
        flash = true,
        isoSpeedRating = true,
        focalLength = true,
        focalLength35mm = true,
        dateTimeOriginal = true,
        dateTimeDigitized = true,
        dateTime = true,
        gps = true,
        gpsAltitude = true,
        countVirtualCopies = true,
        virtualCopies = true,
        masterPhoto = true,
        isVirtualCopy = true,
        countStackInFolderMembers = true,
        stackInFolderMembers = true,
        isInStackInFolder = true,
        stackInFolderIsCollapsed = true,
        stackPositionInFolder = true,
        topOfStackInFolderContainingPhoto = true,
        colorNameForLabel = true,

        -- SDK ≥ 2.0
        fileFormat = true,
        width = true,
        height = true,
        aspectRatio = true,
        isCropped = true,
        dateTimeOriginalISO8601 = true,
        dateTimeDigitizedISO8601 = true,
        dateTimeISO8601 = true,
        lastEditTime = true,
        editCount = true,
        copyrightState = true,

        -- SDK ≥ 3.0
        uuid = true,
        path = true,
        isVideo = true,
        durationInSeconds = true,
        keywords = true,
        customMetadata = true,

        -- SDK ≥ 4.0
        pickStatus = true,

        -- SDK ≥ 4.1
        trimmedDurationInSeconds = true,
        durationRatio = true,
        trimmedDurationRatio = true,
        locationIsPrivate = true,

        -- SDK ≥ 5.0
        smartPreviewInfo = true,

        -- SDK ≥ 6.0
        gpsImgDirection = true,

        -- SDK ≥ 12.1
        bitDepth = true,

        -- SDK ≥ 13.2 (Accessibility)
        --RAW_altTextAccessibility = true,
        --RAW_extDescrAccessibility = true,

        -- SDK ≥ 13.3
        isExported = true,

    }
    return formattedTokenTable, rawTokenTable
end

-- ==========================================================
function pwFunctions.setCustomMetadata(lrPhoto, mdTemplate)
    -- set custom metadata based on template string
    local metaStr = mdTemplate
    local formattedTokenTable, rawTokenTable = pwFunctions.getValidMetadataTokens()

    -- find all {{ }} tokens in the string
    for token in string.gmatch(metaStr, "{{(.-)}}") do
        local replaceValue
        if string.sub(token, 1, 4) == "RAW_" then
            -- raw metadata token
            local rawToken = string.sub(token, 5)
            if rawTokenTable[rawToken] then
                replaceValue = safeGetMetadata(lrPhoto, rawToken, "R")
            else
                replaceValue = "{{" .. token .. "}} not recognised"
            end
        elseif string.sub(token, 1, 4) == "FMT_" then
            -- formatted metadata token
            local fmtToken = string.sub(token, 5)
            if formattedTokenTable[fmtToken] then
                replaceValue = safeGetMetadata(lrPhoto, fmtToken, "F")
            else
                replaceValue = "{{" .. token .. "}} not recognised"
            end
        else
            -- check both formatted and raw token tables
            -- prefer formatted if both exist
            if formattedTokenTable[token] then
                replaceValue = safeGetMetadata(lrPhoto, token, "F")
            elseif rawTokenTable[token] then
                replaceValue = safeGetMetadata(lrPhoto, token, "R")
            else
                replaceValue = "{{" .. token .. "}} not recognised"
            end
        end
        -- ensure replaceValue is string
        if type(replaceValue) ~= "string" then
            replaceValue = utils.serialiseVar(replaceValue)
        end
        -- replace token with value
        metaStr = string.gsub(metaStr, "{{" .. token .. "}}", replaceValue)
    end

    return metaStr
end

-- ==========================================================
function pwFunctions.resizeSettingsDiffer(originalSettings, newSettings)
    -- Compare effective Lightroom resize-related export settings and report first difference.
    local keyDefs = {
        { name = 'LR_size_doConstrain',        type = 'bool' },
        { name = 'LR_size_userWantsConstrain', type = 'bool' },
        { name = 'LR_size_doNotEnlarge',       type = 'bool',   aliases = { 'LR_size_dontEnlarge' } },
        { name = 'LR_size_maxWidth',           type = 'number', aliases = { 'LR_size_maxW' } },
        { name = 'LR_size_maxHeight',          type = 'number', aliases = { 'LR_size_maxH' } },
        { name = 'LR_size_percentage',         type = 'number' },
        { name = 'LR_size_resizeType',         type = 'string' },
        { name = 'LR_size_units',              type = 'string' },
    }

    local function getValue(settings, keyDef)
        local value = settings[keyDef.name]
        if value == nil and keyDef.aliases then
            for _, alias in ipairs(keyDef.aliases) do
                value = settings[alias]
                if value ~= nil then
                    break
                end
            end
        end
        return value
    end

    for _, keyDef in ipairs(keyDefs) do
        local originalRaw = getValue(originalSettings, keyDef)
        local newRaw = getValue(newSettings, keyDef)
        local originalValue = originalRaw
        local newValue = newRaw

        if keyDef.type == 'bool' then
            originalValue = originalRaw and true or false
            newValue = newRaw and true or false
        elseif keyDef.type == 'number' then
            originalValue = tonumber(originalRaw)
            newValue = tonumber(newRaw)
        else
            originalValue = originalRaw ~= nil and tostring(originalRaw) or nil
            newValue = newRaw ~= nil and tostring(newRaw) or nil
        end

        if originalValue ~= newValue then
            return true, keyDef.name, originalRaw, newRaw
        end
    end

    return false
end

-- ==========================================================
function pwFunctions.buildTagIndex(propertyTable)
    -- build reverse index of tagIds to speed up tag processing
    local pwTagTable = propertyTable.tagTable or {}
    local index = {}
    for _, pwTag in pairs(pwTagTable or {}) do
        local pwTagName = pwTag.name_raw or pwTag.name or ""
        local normalized = utils.normaliseWord(pwTagName)
        if normalized ~= "" then
            index[normalized] = pwTag.id
        end
    end
    propertyTable._tagIndex = index
end

-- ==========================================================
function pwFunctions.tagsToIds(propertyTable, tagString)
    -- convert tagString to list of assoiciated tag ids
    -- use _tagIndex which is a reverse lookup table created in pwFunctions.buildTagIndex(propertyTable) when tagTable is refreshed via PiwigoAPI.getTagList(propertyTable)
    -- tagString = comma delimted list of tags for which we want the associated Piwigo Tag ID

    local pwTagTable = propertyTable.tagTable or {}
    local pwTagIndex = propertyTable._tagIndex or {}
    local tagIdList = ""
    local missingTags = {}

    -- convert tagString to table
    local tagTable = utils.stringtoTable(tagString, ",")
    local tagIds = {}
    for _, thisTag in pairs(tagTable) do
        local tagId = ""
        local foundTag = false
        -- look for thisTag in pwTagTable - use pwTagIndex
        local n_thisTag = utils.normaliseWord(thisTag)
        local thisTagId = pwTagIndex[n_thisTag]
        if thisTagId then
            table.insert(tagIds, thisTagId)
        else
            table.insert(missingTags, thisTag)
        end
    end
    tagIdList = table.concat(tagIds, ",")
    return tagIdList, missingTags
end

-- ==========================================================
function pwFunctions.BuildTagString(propertyTable, lrPhoto, collectionSettings)
    -- build text string of keywords on lrPhoto - to be sent to Piwigo
    -- respect LrC includeOnExport flag set in keyword tag editor
    -- respect KwFullHierarchy and KwSynonyms set in publish manager settings
    -- respect keyword filters set at publish service or collections level

    -- set up custom export filters if set
    local KwFullHierarchy = propertyTable.KwFullHierarchy
    local KwSynonyms      = propertyTable.KwSynonyms
    local excludePatterns = utils.parseFilterPatterns(propertyTable.KwFilterExclude)
    local includePatterns = utils.parseFilterPatterns(propertyTable.KwFilterInclude)
    if propertyTable.PWP_customAlbumSettings and collectionSettings and collectionSettings.enableCustom then
        if collectionSettings then
            if collectionSettings.KwFullHierarchy ~= nil then
                KwFullHierarchy = collectionSettings.KwFullHierarchy
            end
            if collectionSettings.KwSynonyms ~= nil then
                KwSynonyms = collectionSettings.KwSynonyms
            end
            if collectionSettings.KwFilterExclude then
                excludePatterns = utils.parseFilterPatterns(collectionSettings.KwFilterExclude)
            end
            if collectionSettings.KwFilterInclude then
                includePatterns = utils.parseFilterPatterns(collectionSettings.KwFilterInclude)
            end
        end
    end

    local hasIncludeRules = includePatterns and #includePatterns > 0
    local hasExcludeRules = excludePatterns and #excludePatterns > 0
    -- build tagTable which will contain the list of unique keywords to be sent to Piwigo
    local tagTable = {}
    for _, thisKeyword in ipairs(lrPhoto:getRawMetadata("keywords")) do
        local kwHierarchy = utils.GetKWHierarchy({}, thisKeyword, 1) -- leaf at [1], parents upwards
        local thisKwHierarchy = {}                                   -- will contain list of keywords to be sent to Piwigo for this kwHierarchy
        local kwLevels = #kwHierarchy

        -- Hierarchy-level filter result:
        -- include if ANY level matches include rule (when include rules exist)
        -- exclude if ANY level matches exclude rule
        local hierarchyIncludeMatch = not hasIncludeRules
        local hierarchyExcludeMatch = false

        for kk = kwLevels, 1, -1 do
            -- traverse the hierarchy from root down to leaf - this way we can check each level against filter rules and stop processing if any level fails filter criteria
            local kwLevel = kwHierarchy[kk]
            local kwAtts = kwLevel:getAttributes()
            if kwAtts.includeOnExport then
                -- this keyword is marked for export - so get name and synonyms and add to tagTable if they satisfy filter rules
                local kwLevelName = kwLevel:getName()
                -- evaluate filters against every hierarchy element
                if hasIncludeRules and not hierarchyIncludeMatch then
                    hierarchyIncludeMatch = utils.checkIncludeKeywordFilter(kwLevelName, includePatterns)
                end
                if hasExcludeRules and not hierarchyExcludeMatch then
                    hierarchyExcludeMatch = utils.checkExcludeKeywordFilter(kwLevelName, excludePatterns)
                end
                local kwLevelSyn = kwLevel:getSynonyms()
                if kk > 1 then
                    if KwFullHierarchy then
                        -- only process beyond leaf node if full hierarchy option is set
                        table.insert(thisKwHierarchy, kwLevelName)
                        if KwSynonyms then
                            -- include Synonyms if option is set
                            for _, syn in pairs(kwLevelSyn) do
                                table.insert(thisKwHierarchy, syn)
                            end
                        end
                    end
                else
                    -- leaf node - always include if export flag is set and it satisfies filter criteria
                    table.insert(thisKwHierarchy, kwLevelName)
                    if propertyTable.KwSynonyms then
                        for _, syn in pairs(kwLevelSyn) do
                            table.insert(thisKwHierarchy, syn)
                        end
                    end
                end
            end
        end

        local includeThisHierarchy = hierarchyIncludeMatch and (not hierarchyExcludeMatch)
        -- add thisKwHierarchy to tagTable
        if includeThisHierarchy then
            for _, kw in ipairs(thisKwHierarchy) do
                if utils.checkTagUnique(kw, tagTable) then
                    table.insert(tagTable, kw)
                end
            end
        end
    end


    -- tagString is comma delimited list of keywords to be sent to Piwigo - convert tagTable to string
    local tagString = ""
    tagString = utils.tabletoString(tagTable, ",")
    return tagString
end

-- ==========================================================
function pwFunctions.wildcardMatch(pattern, text)
    -- match text against a wildcard pattern (* = any chars, ? = single char)
    -- case-insensitive
    -- log:info("utils.wildcardMatch - pattern: " .. pattern .. ", text: " .. text)
    local p = pattern:lower()
    local t = text:lower()
    -- escape Lua magic characters except * and ?
    p = p:gsub("([%.%+%-%^%$%(%)%%])", "%%%1")
    p = p:gsub("%[", "%%[")
    p = p:gsub("%]", "%%]")
    -- convert wildcards to Lua patterns
    p = p:gsub("%*", ".*")
    p = p:gsub("%?", ".")
    -- anchor the pattern
    p = "^" .. p .. "$"
    local match = t:match(p)
    -- log:info("utils.wildcardMatch - match: " .. tostring(match))
    return match ~= nil
end

-- ==========================================================
function pwFunctions.parseFilterPatterns(filterString)
    -- parse filter patterns string into a table (one rule per line, also accepts commas)
    local patterns = {}
    if not filterString or filterString == "" then
        return patterns
    end
    for token in filterString:gmatch("[^\r\n,]+") do
        local trimmed = utils.clean_spaces(token)
        if trimmed ~= "" then
            table.insert(patterns, trimmed)
        end
    end
    return patterns
end

-- ==========================================================
function pwFunctions.buildFilteredKeywordList(keywords, includePatterns, excludePatterns)
    -- build list of keywords to send to Piwigo based on include/exclude patterns
    -- keywords is a table of Class LrKeyword
    local includeKeywords = {}

    for _, kw in ipairs(keywords) do
        local isAllowed = true
        local kwName = kw:getName()
        if excludePatterns and #excludePatterns > 0 then
            for _, pat in ipairs(excludePatterns) do
                if pwFunctions.wildcardMatch(pat, kwName) then
                    isAllowed = false
                    break
                end
            end
        end
        if isAllowed and includePatterns and #includePatterns > 0 then
            local found = false
            for _, pat in ipairs(includePatterns) do
                if pwFunctions.wildcardMatch(pat, kwName) then
                    found = true
                    break
                end
            end
            if not found then
                isAllowed = false
            end
        end

        if isAllowed then
            table.insert(includeKeywords, kw)
        end
    end

    return includeKeywords
end

-- ==========================================================
function pwFunctions.checkIncludeKeywordFilter(kwName, includePatterns)
    -- check if a  keyword satisfies include filter rules
    -- returns: doInclude (bool)

    local doInclude = false
    -- check include rules
    if includePatterns and #includePatterns > 0 then
        for _, pat in ipairs(includePatterns) do
            if pwFunctions.wildcardMatch(pat, kwName) then
                doInclude = true
                break
            end
        end
    else
        -- if no include patterns set, then we want to include all keywords which are not excluded by the exclude patterns
        doInclude = true
    end
    return doInclude
end

-- ==========================================================
function pwFunctions.checkExcludeKeywordFilter(kwName, excludePatterns)
    -- check if a  keyword satisfies exclude filter rules
    -- returns: doExclude (bool)

   local doExclude = false
    -- check exclude rules
    if excludePatterns and #excludePatterns > 0 then
        for _, pat in ipairs(excludePatterns) do
            if pwFunctions.wildcardMatch(pat, kwName) then
                doExclude = true
                break
            end
        end
    end
    return doExclude
end

-- ==========================================================
function pwFunctions.getPhotoMetadata(publishSettings, lrPhoto, collectionSettings)
    -- build set of metadata to be send to Piwigo
    local metaData = {}

    local useTitleFormat = publishSettings.mdTitle
    local useCaptionFormat = publishSettings.mdDescription
    if publishSettings.PWP_customAlbumSettings and collectionSettings then
        if collectionSettings.mdTitle and collectionSettings.mdTitle ~= "" then
            useTitleFormat = collectionSettings.mdTitle
        end
        if collectionSettings.mdDescription and collectionSettings.mdDescription ~= "" then
            useCaptionFormat = collectionSettings.mdDescription
        end
    end

    if useTitleFormat and useTitleFormat ~= "" then
        metaData.Title = utils.setCustomMetadata(lrPhoto, useTitleFormat)
    else
        metaData.Title = lrPhoto:getFormattedMetadata("title") or ""
    end

    if useCaptionFormat and useCaptionFormat ~= "" then
        metaData.Caption = utils.setCustomMetadata(lrPhoto, useCaptionFormat)
    else
        metaData.Caption = lrPhoto:getFormattedMetadata("caption") or ""
    end

    metaData.Creator = lrPhoto:getFormattedMetadata("creator") or ""
    metaData.fileName = lrPhoto:getFormattedMetadata("fileName") or ""

    -- find a populated date field
    local dtOriginal = lrPhoto:getRawMetadata("dateTimeOriginal")
    local dtDigitized = lrPhoto:getRawMetadata("dateTimeDigitized")
    local dt = lrPhoto:getRawMetadata("dateTime")
    local rawDate = nil
    if dtOriginal and dtOriginal ~= 0 then
        rawDate = dtOriginal
    elseif dtDigitized and dtDigitized ~= 0 then
        rawDate = dtDigitized
    elseif dt and dt ~= 0 then
        rawDate = dt
    end
    if not rawDate then
        -- last try - get the source file creation date
        local sourceFile = lrPhoto:getRawMetadata("path")
        if LrFileUtils.exists(sourceFile) then
            rawDate = LrFileUtils.fileAttributes(sourceFile).fileCreationDate
        end
    end
    local useDate = LrDate.timeToUserFormat(rawDate, "%Y-%m-%d %H:%M:%S")
    metaData.dateCreated = useDate or ""
    metaData.tagString = pwFunctions.BuildTagString(publishSettings, lrPhoto, collectionSettings)

    -- GPS coordinates
    local gps = lrPhoto:getRawMetadata("gps")
    if gps then
        metaData.latitude = gps.latitude
        metaData.longitude = gps.longitude
    end
    return metaData
end

-- ==========================================================
-- C O L L E C T I O N   F U N C T I O N S
-- ==========================================================


-- ==========================================================
function pwFunctions.findExistingPwImageId(publishService, lrPhoto, excludeCollection)
    -- Searches if this LR photo is already published in another collection of the same service
    -- Returns the Piwigo remoteId if found, nil otherwise

    -- excludeCollection is an optional parameter -
    -- if provided, this collection will be skipped in the search to avoid finding the same photo in the current collection when checking for duplicates

    local foundPubPhoto = nil
    local foundPubCollection = nil
    local pubPhotoExists = false
    local excludeId = excludeCollection and excludeCollection.localIdentifier


    local function searchInCollection(collection)
        if foundPubPhoto then return end
        if excludeId and collection.localIdentifier == excludeId then
            -- skip excludeCollection
            return
        end

        local pubPhotos = collection:getPublishedPhotos()
        for _, pubPhoto in ipairs(pubPhotos) do
            if pubPhoto:getPhoto().localIdentifier == lrPhoto.localIdentifier then
                local rid = pubPhoto:getRemoteId()
                if rid and rid ~= "" then
                    foundPubPhoto = pubPhoto
                    foundPubCollection = collection
                    pubPhotoExists = true
                    return
                end
            end
        end
    end

    local function searchInSet(collectionSet)
        if foundPubPhoto then return end
        -- Search in child collections
        local childColls = collectionSet:getChildCollections()
        if childColls then
            for _, coll in ipairs(childColls) do
                searchInCollection(coll)
                if foundPubPhoto then return end
            end
        end
        -- Search in child sets (recursive)
        local childSets = collectionSet:getChildCollectionSets()
        if childSets then
            for _, childSet in ipairs(childSets) do
                searchInSet(childSet)
                if foundPubPhoto then return end
            end
        end
    end

    -- Start search from service root
    searchInSet(publishService)

    return pubPhotoExists, foundPubPhoto, foundPubCollection
end

-- ==========================================================
return pwFunctions
