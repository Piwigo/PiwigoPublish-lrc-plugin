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
local function buildCatHierarchy(allCats)
    -- convert flat list of categories to hierarchical table with children tables
    -- findNodeId is the ID of a category we want to return the hierarchy for - if not set then the full hierarchy is returned
    -- 1. Convert Piwigo format categories to nodes with id, name, comment, status, and children fields
    local nodes = {}
    local hierarchy = {}
    for _, cat in ipairs(allCats) do
        local id = tonumber(cat.id)
        nodes[id] = {
            id = id,
            name = cat.name,
            comment = cat.comment,
            status = cat.status,
            children = {}
        }
    end

    -- 2. Convert flat list of nodes to hierarchical structure by attaching children to their parents
    for _, cat in ipairs(allCats) do
        -- uppercats is a comma-separated list like "16,28" or "24,27,34" in descending order of hierarchy
        local path = utils.stringtoTable(cat.uppercats, ",")
        local id = tonumber(cat.id)
        local node = nodes[id]

        if #path == 1 then
            -- Top-level category to create a new top level element in hierarchy table
            hierarchy[#hierarchy + 1] = node
        else
            -- Parent is the previous element in the path (second-to-last element)
            local parent_id = tonumber(path[#path - 1])
            local parent = nodes[parent_id]
            if parent then
                parent.children[#parent.children + 1] = node
            end
        end
    end

    return hierarchy
end

-- ==========================================================
local function findCatTreeByID(node, id)
    if node.id == id then
        return true
    end
    for _, child in ipairs(node.children or {}) do
        local foundNode = findCatTreeByID(child, id)
        if foundNode then
            return true
        end
    end
    return false
end

-- ==========================================================
local function createCollectionsFromCatHierarchy(catNode, parentNode, propertyTable, statusData, progressScope, depth)
    -- Traverses the category hierarchy recursively, creating collections or collections sets as needed
    -- catNode is an category table item returned by pwg.categories.getList
    -- parenNode is the category table item of which this node is a child (blank for top level category)
    -- statusData tracks new and existing collections and sets
    -- depth is used internally to track nesting level.

    -- log:info("createCollectionsFromCatHierarchy - processing " .. catNode.id, catNode.name)


    statusData.numAlbumsProcessed = statusData.numAlbumsProcessed + 1
    progressScope:setCaption("Processed " .. statusData.numAlbumsProcessed .. " of " .. statusData.numAlbums)
    progressScope:setPortionComplete(statusData.numAlbumsProcessed, statusData.numAlbums)
    if progressScope:isCanceled() then
        return statusData
    end

    depth = depth or 0
    if depth > statusData.maxDepth then
        statusData.maxDepth = depth
    end
    -- process catNode
    local rtnColl
    if type(catNode) == 'table' and catNode.id then
        -- catNode is valid and processible
        -- create collection or collectionSet
        local isLeafNode = false
        if utils.nilOrEmpty(catNode.children) then
            -- this category doesn't contain children so it is a leaf node
            isLeafNode = true
        end
        statusData, rtnColl = pwFunctions.createCollection(propertyTable, catNode, parentNode, isLeafNode, statusData)
    end
    -- now recursively process children of catNode
    if catNode.children and type(catNode.children) == 'table' then
        for _, child in ipairs(catNode.children) do
            createCollectionsFromCatHierarchy(child, catNode, propertyTable, statusData, progressScope, depth + 1)
        end
    end
end

-- ==========================================================
local function readAlbumSettings(coll)
    -- LrPublishedCollection and LrPublishedCollectionSet expose settings via
    -- different accessors -- normalise that here.
    local settings
    if coll:type() == "LrPublishedCollectionSet" then
        settings = coll:getCollectionSetInfoSummary().collectionSettings or {}
    elseif coll:type() == "LrPublishedCollection" then
        settings = coll:getCollectionInfoSummary().collectionSettings or {}
    end
end

-- ==========================================================
local function buildAlbumSettings(existingSettings, collDescription, collStatus, propertyTable)
    -- merge the Piwigo album's description/status into a collection(-set)
    -- settings table, respecting the "sync descriptions" preference.
    local settings = existingSettings or {}
    settings.albumDescription = propertyTable.syncAlbumDescriptions and collDescription or ""
    settings.albumPrivate = (collStatus == "private")
    return settings
end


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
local function _noiseText(noise)
    -- Normalise the noise (table with prefix/suffix, or a plain string) to short plain text
    if not noise then return nil end
    local raw
    if type(noise) == "table" then
        raw = (noise.prefix or "") .. (noise.suffix or "")
    else
        raw = tostring(noise)
    end
    local text = utils.stripHtml(raw)
    if not text or text == "" then return nil end
    return string.sub(text, 1, 500)
end

-- ==========================================================
local function _notifyServerNoise(host, noise)
    -- notify users if the server is printing warnings into its API replies
    -- Clears the flag when the noise stops, so a later regression is reported again.

    local shown = prefs.serverNoiseShown or {}
    local text = _noiseText(noise)

    -- LrPrefs only persists on assignment, so copy, modify, then assign back
    local function saveFlag(value)
        local copy = {}
        for k, v in pairs(shown) do copy[k] = v end
        copy[host] = value
        prefs.serverNoiseShown = copy
    end

    if not text then
        if shown[host] then saveFlag(nil) end
        return
    end
    if shown[host] then return end

    LrDialogs.message(
        "Your Piwigo server is printing warnings into its API replies",
        "Connection and publishing still work, because PiwigoPublisher ignores the extra output. " ..
        "It is a server-side problem that could cause trouble later. The server said:\n\n" ..
        text ..
        "\n\nThe message usually names the file responsible (a Piwigo plugin, theme or core). " ..
        "Updating it, changing the PHP version, or hiding deprecation notices in the PHP settings will stop it. " ..
        "You will not be shown this again for " .. host .. " unless it stops and then returns.",
        "info")
    saveFlag(true)
end

-- ==========================================================
local function pwGetSessionStatus(propertyTable)
    -- get user role and token via pwg.session.getStatus
    log:info("pwGetSessionStatus")
    local params = {}

    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    local fullresponse = pwAPI.session_getStatus(host, apikey, params)
    if fullresponse.status == "error" then
        if fullresponse.code and fullresponse.code == 401 then
            LrDialogs.message("Invalid API key")
        elseif fullresponse.code and fullresponse.code == 403 then
            LrDialogs.message("Access forbidden - check your API key and permissions")
        elseif fullresponse.code and fullresponse.code == 404 then
            LrDialogs.message("Resource not found - check your host and endpoint")
        elseif fullresponse.code and fullresponse.code == 500 then
            LrDialogs.message("Internal server error - check your Piwigo server")
        elseif fullresponse.code and fullresponse.code == 502 then
            LrDialogs.message("Bad gateway - check your Piwigo server")
        elseif fullresponse.code and fullresponse.code == 503 then
            LrDialogs.message("Service unavailable - check your Piwigo server")
        else
            LrDialogs.message("Cannot get user status from Piwigo - " .. (fullresponse.errorMessage or "Unknown error"))
        end
        return false
    end

    if fullresponse.status == "ok" and fullresponse.response.stat == "ok" then
        local response = fullresponse.response or {}
        log:info("pwGetSessionStatus - API key session: username=" ..
            tostring(response.result.username) .. ", status=" .. tostring(response.result.status) .. ", connected_with=" .. tostring(response.result.connected_with))
        if response.result.status and (response.result.status == "webmaster") then
            propertyTable.userStatus = response.result.status
            propertyTable.pwVersion = response.result.version
            -- check piwigo version against minimum required version
            local major, minor, revision, suffix = tostring(propertyTable.pwVersion):match("^(%d+)%.(%d+)%.(%d+)(.*)$")
            if not major then
                LrDialogs.message("Unable to determine Piwigo version from '" .. tostring(propertyTable.pwVersion) .. "'")
                return false
            end
            major = tonumber(major)
            minor = tonumber(minor)
            revision = tonumber(revision)
            suffix = tostring(suffix)
            if major < minPiwigoVersion.major or (major == minPiwigoVersion.major and minor < minPiwigoVersion.minor) or (major == minPiwigoVersion.major and minor == minPiwigoVersion.minor and revision < minPiwigoVersion.revision) then
                LrDialogs.message("Piwigo version is lower than the minimum required version for this version of the piwigoPublish plugin - please upgrade Piwigo to at least v" ..
                    minPiwigoVersion.major .. "." .. minPiwigoVersion.minor .. "." .. minPiwigoVersion.revision)
                propertyTable.Connected = false
                propertyTable.ConCheck = true
                return false
            end
            propertyTable.pwVersion = {
                major = major,
                minor = minor,
                revision = revision,
                suffix = suffix
            }
            propertyTable.Connected = true
            propertyTable.ConCheck = false
            propertyTable.ConStatus = "API Key valid for " ..
                effectivePT.userName ..
                "@" ..
                effectivePT.host ..
                " as " ..
                propertyTable.userStatus ..
                " - Piwigo version " ..
                propertyTable.pwVersion.major .. "." .. propertyTable.pwVersion.minor .. "." .. propertyTable.pwVersion.revision .. propertyTable.pwVersion.suffix
            _notifyServerNoise(host, fullresponse.JSON_noise)
            return true
        else
            propertyTable.Connected = false
            propertyTable.ConCheck = true
            LrDialogs.message("Connection to Piwigo successful but user does not have Webmaster status")
            return false
        end
    else
        LrDialogs.message("Cannot log in to Piwigo - ", (fullresponse.errorMessage or "Unknown error"))
        return false
    end
end

-- ==========================================================
local function getContentType(fileName)
    if not fileName or fileName == "" then
        return false, ""
    end
    local extension = LrPathUtils.extension(fileName):lower()
    local isAllowed = false

    extension = extension:lower()
    local contentTypes = {
        ["jpg"] = "image/jpeg",
        ["jpeg"] = "image/jpeg",
        ["png"] = "image/png",
        ["gif"] = "image/gif",
        ["bmp"] = "image/bmp",
        ["tiff"] = "image/tiff"
    }
    local contentType = contentTypes[extension] or nil
    if extension == "png" then
        isAllowed = true
    elseif extension == "jpg" or extension == "jpeg" then
        isAllowed = true
    else
        isAllowed = false
    end
    return isAllowed, contentType
end

-- ==========================================================
-- Normalise Piwigo album tree into index by path and index by ID
local function normalisePiwigoAlbums(piwigoTree)
    -- build normalised view of Piwigo album tree
    local indexByPath = {}
    local indexById = {}
    -- *************************************************
    local function visit(node, parentPath, parentId)
        if not node.name or not node.id then
            return
        end

        -- Album paths must be composed ONLY from normalized keys.
        -- Raw names are for display only.
        local key = utils.makePathKey(node.name)
        local name = node.name
        local path = parentPath and (parentPath .. "/" .. key) or key

        local entry = {
            id = node.id,
            name = name,
            key = key,
            path = path,
            parentId = parentId,
            children = {}
        }

        indexByPath[path] = entry
        indexById[node.id] = entry

        if node.children then
            for _, child in ipairs(node.children) do
                visit(child, path, node.id)
                table.insert(entry.children, path .. "/" .. child.name)
            end
        end
    end
    -- *************************************************
    for _, root in ipairs(piwigoTree) do
        visit(root, nil, nil)
    end

    return indexByPath, indexById
end

-- ==========================================================
local function normalisePublishService(publishService)
    local indexByPath = {}
    local indexById = {}
    local visit
    local visitSet
    local visitCollection
    -- log:info("normalisePublishService - processing\n" .. utils.serialiseVar(publishService))
    -- *************************************************
    visit = function(container, parentPath, parentId)
        local children = container:getChildCollectionSets()
        local collections = container:getChildCollections()

        -- Visit child collection sets first
        for _, set in ipairs(children) do
            visitSet(set, parentPath, parentId)
        end

        -- Then collections
        for _, col in ipairs(collections) do
            visitCollection(col, parentPath, parentId)
        end
    end
    -- *************************************************
    -- Forward declarations
    visitSet = function(set, parentPath, parentId)
        local name = set:getName()
        local key = utils.makePathKey(name)
        local path = parentPath and (parentPath .. "/" .. key) or key

        local entry = {
            id = set.localIdentifier,
            name = name,
            key = key,
            path = path,
            parentId = parentId,
            kind = "set",
            remoteId = set:getRemoteId(),
            children = {}
        }

        indexByPath[path] = entry
        indexById[entry.id] = entry

        -- recurse into this set
        visit(set, path, entry.id)
    end
    -- *************************************************
    visitCollection = function(col, parentPath, parentId)
        local name = col:getName()
        local key = utils.makePathKey(name)
        local path = parentPath and (parentPath .. "/" .. key) or key

        local entry = {
            id = col.localIdentifier,
            name = name,
            key = key,
            path = path,
            parentId = parentId,
            kind = "collection",
            remoteId = col:getRemoteId(),
            children = {} -- always empty
        }

        indexByPath[path] = entry
        indexById[entry.id] = entry

        -- attach to parent
        if parentPath then
            table.insert(indexByPath[parentPath].children, path)
        end
    end

    visit(publishService, nil, nil)
    return indexByPath, indexById
end


-- ==========================================================
local function validatePublishAgainstPiwigo(lrIndexByPath, piwigoIndexByPath, piwigoIndexById, relinkByPath)
    -- relinkByPath: match collections to albums by name path only, even when a collection is
    -- already linked to an existing album (used after cloning a service to another host, where
    -- the old remote ids belong to the other server). Otherwise a collection linked to an
    -- existing album is never relinked: it is listed in issues.differs when its place or name
    -- on Piwigo is not the same as in Lightroom.
    local issues = {
        missingRemote = {},      -- local collection missing on Piwigo
        remoteIdMismatch = {},   -- remoteId != Piwigo ID
        orphanPiwigo = {},       -- Piwigo albums missing locally
        specialCollections = {}, -- Special collections
        differs = {},            -- linked to an existing album at another path: left unchanged
        alreadyLinked = {}       -- album at the same path is linked to another collection: left unchanged
    }

    -- albums by id, and albums that collections are linked to
    local albumById = {}
    for id, entry in pairs(piwigoIndexById or {}) do
        albumById[tostring(id)] = entry
    end
    local function liveAlbum(lrEntry)
        if utils.nilOrEmpty(lrEntry.remoteId) then
            return nil
        end
        return albumById[tostring(lrEntry.remoteId)]
    end
    local linkedAlbums = {}
    if not relinkByPath then
        for _, lrEntry in pairs(lrIndexByPath) do
            local isSpecial = (string.sub(lrEntry.key, 1, 1) == "[" and string.sub(lrEntry.key, -1) == "]") or
                (lrEntry.key:match("^※"))
            if not isSpecial and liveAlbum(lrEntry) then
                linkedAlbums[tostring(lrEntry.remoteId)] = true
            end
        end
    end

    -- 1. Check Lightroom collections against Piwigo
    for path, lrEntry in pairs(lrIndexByPath) do
        if lrEntry.kind == "collection" or lrEntry.kind == "set" then
            -- check for special collections that won't / shouldn't exist on Piwigo as a separate album

            if (string.sub(lrEntry.key, 1, 1) == "[" and string.sub(lrEntry.key, -1) == "]") or
                (lrEntry.key:match("^※")) then
                -- special collection from pwigo published or piwigo export plugins
                -- check remote id is that of parent piwgo album
                table.insert(issues.specialCollections, {
                    key = lrEntry.key,
                    path = path,
                    id = lrEntry.id
                })
            elseif not relinkByPath and liveAlbum(lrEntry) then
                -- linked to an album that exists on Piwigo: never relink it, only report a difference
                local album = liveAlbum(lrEntry)
                if album.path ~= path then
                    table.insert(issues.differs, {
                        path = path,
                        kind = lrEntry.kind,
                        localId = lrEntry.id,
                        remoteId = lrEntry.remoteId,
                        piwigoPath = album.path
                    })
                end
            elseif not relinkByPath and piwigoIndexByPath[path] and
                linkedAlbums[tostring(piwigoIndexByPath[path].id)] then
                -- the album with the same path is already linked to another collection
                table.insert(issues.alreadyLinked, {
                    path = path,
                    kind = lrEntry.kind,
                    localId = lrEntry.id,
                    piwigoId = piwigoIndexByPath[path].id
                })
            else
                local piwigoEntry = piwigoIndexByPath[path]
                if not piwigoEntry then
                    table.insert(issues.missingRemote, {
                        path = path,
                        kind = lrEntry.kind,
                        id = lrEntry.id
                    })
                else
                    -- compare remoteId
                    local remoteId = lrEntry.remoteId
                    local piwigoId = piwigoEntry.id
                    if tostring(remoteId) ~= tostring(piwigoId) then
                        table.insert(issues.remoteIdMismatch, {
                            path = path,
                            kind = lrEntry.kind,
                            localId = lrEntry.id,
                            remoteId = remoteId,
                            piwigoId = piwigoId
                        })
                    end
                end
            end
        end
    end

    -- 2. Optional: detect Piwigo albums missing locally
    for path, piwigoEntry in pairs(piwigoIndexByPath) do
        local lrEntry = lrIndexByPath[path]
        if (piwigoEntry.kind == nil or piwigoEntry.kind == "collection" or piwigoEntry.kind == "set") and not lrEntry then
            table.insert(issues.orphanPiwigo, {
                path = path,
                kind = "collection",
                piwigoId = piwigoEntry.id
            })
        end
    end

    local function byPath(a, b)
        return a.path < b.path
    end
    table.sort(issues.differs, byPath)
    table.sort(issues.alreadyLinked, byPath)

    return issues
end

-- ==========================================================
local function vps_fixRemoteIdMismatchesAndUpdateDets(catalog, propertyTable, publishService, lrIndexByPath,
                                                      lrIndexById, pwIndexByPath, issues)
    -- fix mismtach between collection/set remote id and Piwigo album id  identified in issues.remoteIdMismatch
    local fixRemote = 0
    for _, mismatch in ipairs(issues.remoteIdMismatch) do
        local lrEntry = lrIndexById[mismatch.localId]
        if lrEntry then
            local oldId = lrEntry.remoteId
            lrEntry.remoteId = mismatch.piwigoId
            local colOrSet = catalog:getPublishedCollectionByLocalIdentifier(mismatch.localId)
            -- Determine parent set for setCollectionDets
            local parentSet = nil

            if lrEntry.parentId then
                parentSet = catalog:getPublishedCollectionByLocalIdentifier(lrEntry.parentId)
            end

            -- Call pwFunctions to update collection details in the catalog
            pwFunctions.setCollectionDets(colOrSet, catalog, propertyTable, lrEntry.name, lrEntry.remoteId, parentSet)

            -- Logging
            if not oldId or oldId == "" then
                log:info(string.format("Set missing remoteId and updated collection details for %s: %s -> %s",
                    lrEntry.path, lrEntry.kind, tostring(lrEntry.remoteId)))
            else
                log:info(string.format("Updated remoteId and collection details for %s: %s (old: %s, new: %s)",
                    lrEntry.path, lrEntry.kind, tostring(oldId), tostring(lrEntry.remoteId)))
            end
            fixRemote = fixRemote + 1
        else
            log:warn(string.format("Cannot find Lightroom entry for localId %s (path: %s)", tostring(mismatch.localId),
                mismatch.path))
        end
    end
    return fixRemote
end

-- ==========================================================
local function vps_createMissingPiwigoAlbumsFromIssues(catalog, propertyTable, publishService, lrIndexByPath,
                                                       lrIndexById, pwIndexByPath, issues)
    -- create Piwigo albums identified in issues.missingRemote

    local missing = issues.missingRemote
    -- Sort paths top-down so parents are created before children
    table.sort(missing, function(a, b)
        return #a.path < #b.path
    end)
    -- log:info("createMissingPiwigoAlbumsFromIssues - missing\n",utils.serialiseVar(missing))
    -- log:info("createMissingPiwigoAlbumsFromIssues - lrIndexByPath\n",utils.serialiseVar(lrIndexByPath))
    -- log:info("createMissingPiwigoAlbumsFromIssues - lrIndexById\n",utils.serialiseVar(lrIndexById))
    local numCreated = 0
    local numFailed = 0
    for _, miss in ipairs(missing) do
        local lrEntry = lrIndexByPath[miss.path]
        local colLocalIdentifier = miss.id
        -- Determine parent remote ID
        local parentRemoteId = nil
        local parentSet = nil
        local parentLocalIdentifier = nil
        if lrEntry.parentId then
            local parentEntry = lrIndexById[lrEntry.parentId]
            if parentEntry then
                parentRemoteId = parentEntry.remoteId
                parentLocalIdentifier = parentEntry.id
                parentSet = catalog:getPublishedCollectionByLocalIdentifier(parentLocalIdentifier)
            end
        end

        -- get publishedCollection

        local ColOrSet = catalog:getPublishedCollectionByLocalIdentifier(colLocalIdentifier)

        -- log:info("createMissingPiwigoAlbumsFromIssues - ColOrSet is " .. ColOrSet:getName() ..", a " .. ColOrSet:type())
        -- Create album in Piwigo
        local metaData = {}
        local callStatus = {}
        local albumName = lrEntry.name
        metaData.name = albumName
        metaData.parentCat = parentRemoteId
        local albumId
        local albumUrl

        -- log:info("createMissingPiwigoAlbumsFromIssues - creating pwAlbum " .. albumName .. " under " .. (parentRemoteId or ""))
        if lrEntry.parentId and utils.nilOrEmpty(parentRemoteId) then
            -- the parent set has no Piwigo album, so the album would end up in the wrong place
            log:info("createMissingPiwigoAlbumsFromIssues - parent of " .. miss.path .. " has no Piwigo album")
            callStatus.status = false
        else
            callStatus = pwFunctions.pwCategoriesAdd(propertyTable, ColOrSet, metaData, callStatus)
        end

        if callStatus and callStatus.status then
            -- reset album id to newly created one
            albumId = callStatus.newCatId
            albumUrl = callStatus.albumURL
            pwFunctions.setCollectionDets(ColOrSet, catalog, propertyTable, albumName, albumId, parentSet)
            numCreated = numCreated + 1
        else
            log:info("createMissingPiwigoAlbumsFromIssues - unable to create pwAlbum " .. albumName .. " under " ..
                (parentRemoteId or ""))
            numFailed = numFailed + 1
        end

        -- Update Lightroom entry
        lrEntry.remoteId = albumId

        -- Update Piwigo index
        pwIndexByPath[miss.path] = {
            id = albumId,
            name = lrEntry.name,
            key = lrEntry.key,
            path = miss.path,
            parentId = lrEntry.parentId,
            kind = lrEntry.kind,
            children = {}
        }
        -- Attach to parent in Piwigo index
        if parentRemoteId and lrEntry.parentId then
            local lrIndexByIdEntry = lrIndexById[lrEntry.parentId]
            local parentPath = lrIndexByIdEntry.path
            table.insert(pwIndexByPath[parentPath].children, miss.path)
        end
        log:info(string.format("Created missing Piwigo %s: %s (ID %s)", lrEntry.kind, miss.path, tostring(albumId)))
    end

    return numCreated, numFailed
end

-- ==========================================================
local function vps_fixSpecialCollections(catalog, propertyTable, publishService, lrIndexByPath, lrIndexById,
                                         pwIndexByPath, issues)
    -- fix mismtach between collection/set remote id and Piwigo album id  identified in issues.remoteIdMismatch
    local fixSpecial = 0

    for _, specialCollection in ipairs(issues.specialCollections) do
        local scIdentifier = specialCollection.id

        local scColOrSet = catalog:getPublishedCollectionByLocalIdentifier(scIdentifier)

        if scColOrSet then
            -- if this is a special collection created by this plugin, check remote is correct
            -- if an alloyphoto imported special collection, rename and check remote id is correct
            -- get parent
            local scName = scColOrSet:getName()
            local scRemoteId = scColOrSet:getRemoteId()
            local parentColSet = scColOrSet:getParent()

            if parentColSet then
                local parentName = parentColSet:getName()
                local parentRemoteId = parentColSet:getRemoteId()
                local checkName = pwFunctions.buildSpecialCollectionName(parentName)
                if (checkName ~= scName) or (scRemoteId ~= parentRemoteId) then
                    pwFunctions.setCollectionDets(scColOrSet, catalog, propertyTable, checkName, parentRemoteId,
                        parentColSet)
                    fixSpecial = fixSpecial + 1
                end
            end
        end
    end
    return fixSpecial
end

-- ==========================================================
local function vps_countSpecialCollectionsToFix(catalog, issues, changingIds)
    -- how many special collections vps_fixSpecialCollections will change: those out of step
    -- with their set now, and those whose set is about to get a new remote id
    local count = 0
    for _, specialCollection in ipairs(issues.specialCollections) do
        local scColOrSet = catalog:getPublishedCollectionByLocalIdentifier(specialCollection.id)
        local parentColSet = scColOrSet and scColOrSet:getParent()
        if parentColSet then
            if changingIds[parentColSet.localIdentifier] or
                (pwFunctions.buildSpecialCollectionName(parentColSet:getName()) ~= scColOrSet:getName()) or
                (scColOrSet:getRemoteId() ~= parentColSet:getRemoteId()) then
                count = count + 1
            end
        end
    end
    return count
end

-- ==========================================================
local function vps_confirmChanges(catalog, issues)
    -- show what Check and Link will change and ask before changing anything
    local MAX_LISTED = 10
    local changingIds = {}
    for _, miss in ipairs(issues.missingRemote) do
        changingIds[miss.id] = true
    end
    for _, mismatch in ipairs(issues.remoteIdMismatch) do
        changingIds[mismatch.localId] = true
    end
    local numSpecial = vps_countSpecialCollectionsToFix(catalog, issues, changingIds)
    local numChanges = #issues.missingRemote + #issues.remoteIdMismatch + numSpecial

    local lines = {
        string.format("Albums to create on Piwigo: %d", #issues.missingRemote),
        string.format("Collections to link to the Piwigo album with the same name and place: %d",
            #issues.remoteIdMismatch),
        string.format("Special collections to update to match their set: %d", numSpecial),
    }
    local function addList(title, entries, describe)
        if #entries == 0 then
            return
        end
        table.insert(lines, "")
        table.insert(lines, string.format(title, #entries))
        for i, entry in ipairs(entries) do
            if i > MAX_LISTED then
                table.insert(lines, string.format("  ... and %d more (see the log file)", #entries - MAX_LISTED))
                break
            end
            table.insert(lines, "  " .. describe(entry))
        end
    end
    addList("Linked to an album that is elsewhere or named differently on Piwigo, left unchanged: %d",
        issues.differs, function(d)
            return d.path .. "  (Piwigo: " .. d.piwigoPath .. ")"
        end)
    addList("Not linked, because the album with the same name and place is linked to another collection: %d",
        issues.alreadyLinked, function(a)
            return a.path
        end)
    table.insert(lines, "")
    table.insert(lines, "Collections already linked to an existing Piwigo album are never relinked.")

    if numChanges == 0 then
        LrDialogs.message("Check and Link Piwigo Structure", "Nothing to create or link.\n\n" ..
            table.concat(lines, "\n"), "info")
        return false
    end
    local result = LrDialogs.confirm("Check and Link Piwigo Structure: apply these changes?",
        table.concat(lines, "\n"), "Apply", "Cancel")
    return result == "ok"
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
function pwFunctions.buildRemoteUrl(host, catId, imageId)
    if not host then
        return nil
    end
    local albumeUrl, imageUrl
    if catId then
        albumeUrl = host .. "/index.php?/category/" .. tostring(catId)
    end
    if imageId then
        imageUrl = albumeUrl .. "/picture.php?/" .. tostring(imageId)
    end

    return albumeUrl, imageUrl
end

-- ==========================================================
function pwFunctions.extractPwImageIdFromUrl(url, expectedHost)
    -- Extracts the Piwigo image_id from a URL like "http://host/picture.php?/822/..."
    -- Verifies that the URL matches the expected host
    if not url or url == "" then
        return nil
    end
    if expectedHost and not url:find(expectedHost, 1, true) then
        return nil
    end

    local imageId = url:match("picture%.php%?/(%d+)")
    return imageId
end

-- ==========================================================
-- I M A G E   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.checkPhoto(propertyTable, pwImageID)
    log:info("pwFunctions.checkPhoto")
    -- check if image with this id exists on Piwigo
    -- pwg.images.getInfo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    local rtnStatus = {}
    rtnStatus.status = false
    if not (pwImageID) or pwImageID == "" then
        return rtnStatus
    end

    local status, statusDes
    local params = { {
        name = "image_id",
        value = pwImageID
    } }

    local fullResponse = pwAPI.images_getInfo(host, apikey, params)
    if fullResponse.status == "error" then
        LrDialogs.message("Cannot get image information from Piwigo - ", (fullResponse.errorMessage or "Unknown error"))
        rtnStatus.httpStatus = fullResponse.status
        rtnStatus.httpStatusDes = (fullResponse.errorMessage or "Unknown error")
    elseif fullResponse.status == "ok" then
        if fullResponse.response.stat == "ok" then
            local imageDets = fullResponse.response.result
            rtnStatus.imageDets = imageDets
            rtnStatus.status = true
        else
            LrDialogs.message("Cannot get image information from Piwigo - ", (fullResponse.errorMessage or "Unknown error"))
            rtnStatus.httpStatus = fullResponse.status
            rtnStatus.httpStatusDes = (fullResponse.errorMessage or "Unknown error")
        end
    else
        LrDialogs.message("Unexpected response from Piwigo - ", (fullResponse.errorMessage or "Unknown error"))
        rtnStatus.httpStatus = fullResponse.status
        rtnStatus.httpStatusDes = (fullResponse.errorMessage or "Unknown error")
    end
    return rtnStatus
end

-- ==========================================================
function pwFunctions.associateImageToCategory(propertyTable, imageId, categoryId)
    -- Associates an existing Piwigo image to an additional category without re-uploading
    log:info("pwFunctions.associateImageToCategory - imageId: " .. tostring(imageId) .. ", categoryId: " .. tostring(categoryId))

    local callStatus = { status = false }
    local rv
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    if not (imageId) or imageId == "" then
        return callStatus
    end
    if not (categoryId) or categoryId == "" then
        return callStatus
    end

    -- Check connection
    if not effectivePT.Connected then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            callStatus.statusMsg = "Cannot connect to Piwigo"
            return callStatus
        end
    end

    local params = {
        { name = "image_id",            value = tostring(imageId) },
        { name = "categories",          value = tostring(categoryId) },
        { name = "multiple_value_mode", value = "append" },
    }
    local fullResponse = pwAPI.images_setInfo(host, apikey, params)
    if fullResponse.status == "ok" then
        callStatus.status = true
        callStatus.remoteid = imageId
        callStatus.remoteurl = string.format("%s/picture.php?/%s/category/%s", host, imageId, categoryId)
    else
        callStatus.statusMsg = fullResponse.errorMessage or "Association failed"
    end

    return callStatus
end

-- ==========================================================
function pwFunctions.dissociateImageFromCategory(propertyTable, imageId, categoryId)
    -- Removes an image from a specific category WITHOUT deleting the image
    -- Uses pwg.images.setInfo to update categories list (excluding the target category)
    log:info("pwFunctions.dissociateImageFromCategory - imageId: " ..
        tostring(imageId) .. ", categoryId: " .. tostring(categoryId))

    local callStatus = { status = false }
    local rv
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    if not (imageId) or imageId == "" then
        return callStatus
    end
    if not (categoryId) or categoryId == "" then
        return callStatus
    end

    -- Check connection
    if not effectivePT.Connected then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            callStatus.statusMsg = "Cannot connect to Piwigo"
            return callStatus
        end
    end

    -- First, get current categories for this image
    local checkStatus = pwFunctions.checkPhoto(effectivePT, imageId)
    if not checkStatus.status then
        callStatus.statusMsg = "Cannot find image " .. tostring(imageId) .. " on Piwigo"
        return callStatus
    end

    local imageDets = checkStatus.imageDets
    local currentCategories = imageDets.categories or {}

    -- Build new categories list excluding the target category
    local newCategoryIds = {}
    for _, cat in ipairs(currentCategories) do
        if tostring(cat.id) ~= tostring(categoryId) then
            table.insert(newCategoryIds, tostring(cat.id))
        end
    end
    callStatus.deletedImage = false
    -- If image would be orphaned (no remaining categories), delete it entirely
    if #newCategoryIds == 0 then
        local delcallStatus = pwFunctions.deletePhoto(effectivePT, categoryId, imageId, callStatus)
        if delcallStatus.status then
            callStatus.status = true
            callStatus.statusMsg = "Image removed from category and deleted (was orphaned)"
        else
            callStatus.statusMsg = delcallStatus.statusMsg or "Failed to delete orphaned image"
        end

        callStatus.deletedImage = true
    else
        -- Update image with new categories list (replaces all associations)
        local categoriesStr = table.concat(newCategoryIds, ";")
        local params = {
            { name = "image_id",            value = tostring(imageId) },
            { name = "categories",          value = categoriesStr },
            { name = "multiple_value_mode", value = "replace" },
        }
        local fullResponse = pwAPI.images_setInfo(host, apikey, params)
        if fullResponse.status == "ok" then
            callStatus.status = true
            log:info("pwFunctions.dissociateImageFromCategory - success")
        else
            callStatus.statusMsg = fullResponse.errorMessage or "Association failed"
            log:info("pwFunctions.dissociateImageFromCategory - failed: " .. callStatus.statusMsg)
        end
    end

    return callStatus
end

-- ==========================================================
function pwFunctions.updateGallery(propertyTable, exportFilename, metaData)
    -- update gallery with image via pwg.images.addSimple

    local callStatus = {}
    callStatus.status = false

    local rv
    local callStatus = {}
    callStatus.status = false
    callStatus.statusMsg = ""


    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            callStatus.statusMsg = "pwFunctions.updateGallery - cannot connect to piwigo at " .. effectivePT.host
            callStatus.status = false
            return callStatus
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions.updateGallery - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to update metadata"
        callStatus.status = false
        return callStatus
    end

    -- check if the file type is allowed for upload

    local isAllowed, contentType = getContentType(exportFilename)
    if not isAllowed then
        callStatus.statusMsg = "Upload failed - forbidden file type"
        LrDialogs.message("Cannot upload " .. LrPathUtils.leafName(exportFilename) ..
            " to Piwigo - forbidden file type. Check file settings in Publishing Manager.")
        return callStatus
    end


    local params = { {
        name = "category",
        value = metaData.Albumid
    } }
    if metaData.Title and metaData.Title ~= "" then
        table.insert(params, {
            name = "name",
            value = metaData.Title
        })
    end
    if metaData.Creator and metaData.Creator ~= "" then
        table.insert(params, {
            name = "author",
            value = metaData.Creator
        })
    end
    if metaData.Caption and metaData.Caption ~= "" then
        table.insert(params, {
            name = "comment",
            value = metaData.Caption
        })
    end
    -- keywords
    if metaData.tagString and metaData.tagString ~= "" then
        table.insert(params, {
            name = "tags",
            value = metaData.tagString
        })
    end

    if metaData.Remoteid ~= "" then
        -- check if remote photo exists and ignore parameter if not
        log:info("pwFunctions.updateGallery - checking for existing photo with remoteid " .. metaData.Remoteid)
        local rtnStatus = pwFunctions.checkPhoto(propertyTable, metaData.Remoteid)
        if rtnStatus.status then
            -- image exists - so we will update
            table.insert(params, {
                name = "image_id",
                value = tostring(metaData.Remoteid)
            })
        end
    end

    table.insert(params, {
        name = "image",
        filePath = exportFilename,
        fileName = LrPathUtils.leafName(exportFilename),
        contentType = contentType
    })

    local uploadSuccess = false
    -- Build multipart POST request to pwg.images.addSimple

    local fullResponse = pwAPI.images_addSimple(host, apikey, params)
    if fullResponse.status == "ok" then
        -- finalise upload via pwg.images.uploadCompleted
        callStatus.remoteid = fullResponse.response.result.image_id
        callStatus.remoteurl = fullResponse.response.result.url
        -- finalise upload via pwg.images.uploadCompleted
        params = { {
            name = "method",
            value = "pwg.images.uploadCompleted"
        }, {
            name = "image_id",
            value = tostring(callStatus.remoteid)
        }, {
            name = "pwg_token",
            value = propertyTable.token
        }, {
            name = "category_id",
            value = metaData.Albumid
        } }
        local uploadCompletedResponse = pwAPI.images_uploadCompleted(host, apikey, params)
        if uploadCompletedResponse.status == "ok" then
            uploadSuccess = true
            callStatus.status = true
            callStatus.statusMsg = ""
        else
            callStatus.statusMsg = "Cannot finalise upload - " .. metaData.fileName .. " to Piwigo - " ..
                (uploadCompletedResponse.errorMessage or "Unknown error")
            LrDialogs.message(callStatus.statusMsg)
        end
    elseif fullResponse.status == "error" then
        callStatus.status = false
        callStatus.statusMsg = "Upload failed - " .. (fullResponse.errorMessage or "Unknown error")
    else
        callStatus.status = false
        callStatus.statusMsg = "Upload failed - Unknown error"
    end
    return callStatus
end

-- ==========================================================
function pwFunctions.updateMetadata(propertyTable, lrPhoto, metaData)
    -- update metadata of photo on Piwigo

    local rv
    local callStatus = {}
    callStatus.status = false
    callStatus.statusMsg = ""


    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            callStatus.statusMsg = "pwFunctions.updateMetadata - cannot connect to piwigo at " .. effectivePT.host
            callStatus.status = false
            return callStatus
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions.updateMetadata - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to update metadata"
        callStatus.status = false
        return callStatus
    end

    if metaData.Remoteid ~= "" then
        local rtnStatus = pwFunctions.checkPhoto(propertyTable, metaData.Remoteid)
        if not rtnStatus.status then
            log:info("pwFunctions.updateMetadata - checking for existing photo with remoteid " .. metaData.Remoteid)
            callStatus.statusMsg = "pwFunctions.updateMetadata - cannot locate image " .. metaData.Remoteid ..
                " on Piwigo - cannot update metadata"
            return callStatus
        end
    else
        log:info("pwFunctions.updateMetadata - checking for existing photo with remoteid " .. metaData.Remoteid)
        callStatus.statusMsg = "pwFunctions.updateMetadata - missing Piwigo image ID - cannot update metadata"
        return callStatus
    end

    -- sanity check metadata
    metaData.Creator = metaData.Creator or ""
    metaData.Title = metaData.Title or ""
    metaData.Caption = metaData.Caption or ""
    metaData.dateCreated = metaData.dateCreated or ""
    metaData.tagString = metaData.tagString or ""
    -- parameters for POST

    local params = { {
        name = "image_id",
        value = tostring(metaData.Remoteid)
    }, {
        name = "single_value_mode",
        value = "replace"
    }, -- force metadata to be replaced rather than appended
        {
            name = "multiple_value_mode",
            value = "replace"
        }, -- force tags to be replaced rather than appended
        {
            name = "pwg_token",
            value = propertyTable.token
        } }

    if metaData.Title and metaData.Title ~= "" then
        table.insert(params, {
            name = "name",
            value = metaData.Title
        })
    end
    if metaData.Creator and metaData.Creator ~= "" then
        table.insert(params, {
            name = "author",
            value = metaData.Creator
        })
    end
    if metaData.dateCreated and metaData.dateCreated ~= "" then
        table.insert(params, {
            name = "date_creation",
            value = metaData.dateCreated
        })
    end
    if metaData.Caption and metaData.Caption ~= "" then
        table.insert(params, {
            name = "comment",
            value = metaData.Caption
        })
    end

    -- GPS coordinates
    if metaData.latitude and metaData.longitude then
        table.insert(params, {
            name = "latitude",
            value = tostring(metaData.latitude)
        })
        table.insert(params, {
            name = "longitude",
            value = tostring(metaData.longitude)
        })
    end

    -- keywords
    if metaData.tagString and metaData.tagString ~= "" then
        -- convert tagString to list of tagIDS
        if not (propertyTable.tagTable) then
            -- get list of all tagIDs if not already available
            rv, propertyTable.tagTable = pwFunctions.getTagList(propertyTable)
            if not rv then
                callStatus.statusMsg = 'pwFunctions:updateMetadata - cannot get taglist from Piwigo'
                return callStatus
            end
            pwFunctions.buildTagIndex(propertyTable)
        end
        local tagIdList, missingTags = pwFunctions.tagsToIds(propertyTable, metaData.tagString)

        if #missingTags > 0 then
            -- need to create tags for missingTags
            local rtnStatus, newTags = pwFunctions.createTags(propertyTable, missingTags)
            if rtnStatus and rtnStatus.status then
                -- add new tags to image's tag id list
                tagIdList = tagIdList .. "," .. utils.tabletoString(newTags, ",")
            end
        end

        if tagIdList and tagIdList ~= "" then
            table.insert(params, {
                name = "tag_ids",
                value = tagIdList
            })
        end
    end
    local fullResponse = pwAPI.images_setInfo(host, apikey, params)
    -- now update Piwigo
    if fullResponse.status == "error" then
        callStatus.statusMsg = "Unable to set metadata - " .. (fullResponse.errorMessage or "Unknown error")
        return callStatus
    end
    callStatus.status = true
    return callStatus
end

-- ==========================================================
function pwFunctions.deletePhoto(propertyTable, pwCatID, pwImageID, callStatus)
    -- delete image from piwigo via pwg.images.delete

    local rv

    callStatus.status = false
    callStatus.statusMsg = ""

    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            callStatus.statusMsg = "pwFunctions.deletePhoto - cannot connect to piwigo at " .. effectivePT.host

            return callStatus
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions.deletePhoto - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to delete photo"

        return callStatus
    end

    if pwImageID == "" then
        callStatus.statusMsg = "pwFunctions.deletePhoto - missing Piwigo image ID - cannot delete photo"
        return callStatus
    end

    local params = { {
        name = "image_id",
        value = tostring(pwImageID)
    } }
    local fullResponse = pwAPI.images_delete(host, apikey, params)
    if fullResponse.status == "error" then
        callStatus.statusMsg = "Unable to delete photo - " .. (fullResponse.errorMessage or "Unknown error")
    elseif fullResponse.status == "ok" then
        callStatus.status = true
        callStatus.statusMsg = ""
    else
        callStatus.statusMsg = "pwFunctions.deletePhoto - unexpected response status: " .. tostring(fullResponse.status)
    end

    return callStatus
end

-- ==========================================================
function pwFunctions.pwImagesSetRank(publishSettings, categoryId, imageIdSequence)
    -- Set the display rank (sort order) of images within a Piwigo album
    -- pwg.images.setRank expects image_id as an array (WS_PARAM_FORCE_ARRAY).
    -- We therefore send repeated image_id[] form fields in the order Lightroom provides.

    log:info("pwFunctions.pwImagesSetRank - category " .. tostring(categoryId) ..
        ", " .. #imageIdSequence .. " images")

    local callStatus = {}
    callStatus.status = false
    callStatus.statusMsg = ""

    if not categoryId or #imageIdSequence == 0 then
        callStatus.statusMsg = "pwFunctions.pwImagesSetRank - missing categoryId or empty sequence"
        return callStatus
    end

    local rv

    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(publishSettings)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            callStatus.statusMsg = "pwFunctions.pwImagesSetRank - cannot connect to piwigo at " .. effectivePT.host

            return callStatus
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions.pwImagesSetRank - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to set image rank"

        return callStatus
    end

    local params = { {
        name = "method",
        value = "pwg.images.setRank"
    }, {
        name = "category_id",
        value = tostring(categoryId)
    } }

    -- Add ordered image ids as array entries: image_id[]=123&image_id[]=456...
    local validIdCount = 0
    for _, id in ipairs(imageIdSequence) do
        local n = tonumber(id)
        if n and n > 0 then
            table.insert(params, {
                name = "image_id[]",
                value = tostring(math.floor(n))
            })
            validIdCount = validIdCount + 1
        end
    end

    if validIdCount == 0 then
        callStatus.statusMsg = "pwFunctions.pwImagesSetRank - no valid positive image IDs in sequence"
        return callStatus
    end
    local fullResponse = pwAPI.images_setRank(host, apikey, params)
    if fullResponse.status == "error" then
        log:info("pwFunctions.pwImagesSetRank - " .. (fullResponse.errorMessage or "unknown error"))
        callStatus.statusMsg = "pwFunctions.pwImagesSetRank - " .. (fullResponse.errorMessage or "unknown error")
    elseif fullResponse.status == "ok" then
        callStatus.status = true
        log:info("pwFunctions.pwImagesSetRank - success for category " .. tostring(categoryId))
    else
        log:info("pwFunctions.pwImagesSetRank - unexpected response status: " .. tostring(fullResponse.status))
        callStatus.statusMsg = "pwFunctions.pwImagesSetRank - unexpected response status: " .. tostring(fullResponse.status)
    end

    return callStatus
end

-- ==========================================================
-- K E Y W O R D S   &   M E T A D A T A   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.getTagList(propertyTable)
    -- return table of all tags on Piwigo host

    local rv
    local host = propertyTable.host
    local apiKey = propertyTable.PWP_apiKey
    local params = {}
    local fullresponse = pwAPI.tags_getAdminList(host, apiKey, params)
    if fullresponse.status == "error" then
        LrDialogs.message("Cannot get tag list from Piwigo - ", (fullresponse.errorMessage or "Unknown error"))
        return false
    elseif fullresponse.status == "ok" then
        local response = fullresponse.response or {}

        if response.stat == "ok" then
            local allTags = response.result.tags or nil

            propertyTable.tagTable = allTags
            return true, allTags
        end
        LrDialogs.message("Unexpected response status from Piwigo - ", (response.stat or "Unknown status"))
        return false
    else
        LrDialogs.message("Unexpected response status from Piwigo - ", (fullresponse.status or "Unknown status"))
        return false
    end
end

-- ==========================================================
function pwFunctions.refreshTagTable(propertyTable)
    -- refresh the tag table for the given property table

    local rv, allTags = pwFunctions.getTagList(propertyTable)
    if not rv then
        return false
    end
    propertyTable.tagTable = allTags
    pwFunctions.buildTagIndex(propertyTable)
    return true
end

-- ==========================================================
function pwFunctions.createTags(propertyTable, missingTags)
    -- create a Piwigo tag for each entry in missingTags using pwg.tags.add
    -- return comma speparated list of created id
    -- update propertyTable.allTags

    local rv
    local createdTagIds = {}
    if #missingTags == 0 then
        return false, createdTagIds
    end
    local callStatus = {}
    callStatus.status = false
    callStatus.statusMsg = ""


    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            callStatus.statusMsg = "pwFunctions.createTags - cannot connect to piwigo at " .. effectivePT.host
            callStatus.status = false
            return callStatus, createdTagIds
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions.createTags - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to add tags"
        callStatus.status = false
        return callStatus, createdTagIds
    end

    for _, tagString in pairs(missingTags) do
        local params = { {
            name = "name",
            value = tagString
        } }

        local fullResponse = pwAPI.tags_add(host, apikey, params)
        if fullResponse.status == "ok" then
            local tagID = fullResponse.response.result.id
            table.insert(createdTagIds, tagID)
        elseif fullResponse.status == "error" then
            LrDialogs.message("Cannot add tag " .. tagString .. " to Piwigo - ",
                (fullResponse.errorMessage or "Unknown error"))
        else
            LrDialogs.message("Cannot add tag " .. tagString .. " to Piwigo - ",
                (fullResponse.errorMessage or "Unknown error"))
        end
    end

    -- refresh cached tag list
    rv, propertyTable.tagTable = pwFunctions.getTagList(propertyTable)
    pwFunctions.buildTagIndex(propertyTable)
    callStatus.status = true
    callStatus.statusMsg = "Tags created successfully"
    return callStatus, createdTagIds
end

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
    -- use _tagIndex which is a reverse lookup table created in pwFunctions.buildTagIndex(propertyTable) when tagTable is refreshed via pwFunctions.getTagList(propertyTable)
    -- tagString = comma delimted list of tags for which we want the associated Piwigo Tag ID

    local pwTagTable = propertyTable.tagTable or {}
    if #pwTagTable == 0 then
        -- get tags from Piwigo
        pwFunctions.refreshTagTable(propertyTable)
    end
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
    local excludePatterns = pwFunctions.parseFilterPatterns(propertyTable.KwFilterExclude)
    local includePatterns = pwFunctions.parseFilterPatterns(propertyTable.KwFilterInclude)
    if propertyTable.PWP_customAlbumSettings and collectionSettings and collectionSettings.enableCustom then
        if collectionSettings then
            if collectionSettings.KwFullHierarchy ~= nil then
                KwFullHierarchy = collectionSettings.KwFullHierarchy
            end
            if collectionSettings.KwSynonyms ~= nil then
                KwSynonyms = collectionSettings.KwSynonyms
            end
            if collectionSettings.KwFilterExclude then
                excludePatterns = pwFunctions.parseFilterPatterns(collectionSettings.KwFilterExclude)
            end
            if collectionSettings.KwFilterInclude then
                includePatterns = pwFunctions.parseFilterPatterns(collectionSettings.KwFilterInclude)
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
                    hierarchyIncludeMatch = pwFunctions.checkIncludeKeywordFilter(kwLevelName, includePatterns)
                end
                if hasExcludeRules and not hierarchyExcludeMatch then
                    hierarchyExcludeMatch = pwFunctions.checkExcludeKeywordFilter(kwLevelName, excludePatterns)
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
        metaData.Title = pwFunctions.setCustomMetadata(lrPhoto, useTitleFormat)
    else
        metaData.Title = lrPhoto:getFormattedMetadata("title") or ""
    end

    if useCaptionFormat and useCaptionFormat ~= "" then
        metaData.Caption = pwFunctions.setCustomMetadata(lrPhoto, useCaptionFormat)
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
function pwFunctions.storeImageMetaData(catalog, lrPhoto, pluginData)
    -- set metadata for photo
    catalog:withWriteAccessDo("Updating " .. lrPhoto:getFormattedMetadata("fileName"), function()
        lrPhoto:setPropertyForPlugin(_PLUGIN, "pwHostURL", pluginData.pwHostURL)
        lrPhoto:setPropertyForPlugin(_PLUGIN, "pwAlbumName", pluginData.albumName)
        lrPhoto:setPropertyForPlugin(_PLUGIN, "pwAlbumURL", pluginData.albumUrl)
        lrPhoto:setPropertyForPlugin(_PLUGIN, "pwImageURL", pluginData.imageUrl)
        lrPhoto:setPropertyForPlugin(_PLUGIN, "pwUploadDate", pluginData.pwUploadDate)
        lrPhoto:setPropertyForPlugin(_PLUGIN, "pwUploadTime", pluginData.pwUploadTime)
        lrPhoto:setPropertyForPlugin(_PLUGIN, "pwCommentSync", pluginData.pwCommentSync)
    end)
end

-- ==========================================================
function pwFunctions.updateMetaDataforCollection(propertyTable, pubCollection, metaData)
    -- function to update metadata on all photos in a published collection
    log:info("pwFunctions.updateMetaDataforCollection - collection " .. pubCollection:getName())
    local catalog = LrApplication.activeCatalog()
    local pubphotos = pubCollection:getPublishedPhotos()
    local catId = pubCollection:getRemoteId()
    local albumName = metaData.name or ""

    for _, pubPhoto in ipairs(pubphotos) do
        local lrPhoto = pubPhoto:getPhoto()
        local photoRemoteId = pubPhoto:getRemoteId() or ""
        local mdRemoteUrl = lrPhoto:getPropertyForPlugin(_PLUGIN, "pwImageURL") or ""
        local checkUrl = string.format("%s/picture.php?/%s/category/%s", propertyTable.host, photoRemoteId,
            tostring(catId))

        if mdRemoteUrl == checkUrl then
            -- photo metadata is from this collection - update metadata fields
            -- update metadata fields in lrPhoto
            catalog:withWriteAccessDo("Updating " .. lrPhoto:getFormattedMetadata("fileName"), function()
                lrPhoto:setPropertyForPlugin(_PLUGIN, "pwAlbumName", albumName)
            end)
        end
    end
end

-- ==========================================================
function pwFunctions.updateMetaDataforCollectionSet(propertyTable, pubCollectionSet, metaData)
    -- function to update metadata on all photos in a published collection
    log:info("pwFunctions.updateMetaDataforCollectionSet - collection " .. pubCollectionSet:getName())
    local catalog = LrApplication.activeCatalog()
    local collSetName = pubCollectionSet:getName()
    local remoteId = pubCollectionSet:getRemoteId()
    local scCollSetName = pwFunctions.buildSpecialCollectionName(metaData.name or "")
    -- look for special collection in children of this set
    if pubCollectionSet:getChildCollections() == nil then
        -- no child collections so nothing to do
        return
    end

    for _, childColl in ipairs(pubCollectionSet:getChildCollections()) do
        local thisName = childColl:getName()
        if pwFunctions.isSpecialCollection(thisName) then
            -- found special collection - update metadata for photos in this collection
            log:info("pwFunctions.updateMetaDataforCollectionSet - renaming special collection " .. thisName .. " to " ..
                scCollSetName)
            pwFunctions.setCollectionDets(childColl, catalog, propertyTable, scCollSetName, remoteId, pubCollectionSet)
            pwFunctions.updateMetaDataforCollection(propertyTable, childColl, metaData)
        end
    end
end

-- ==========================================================
-- C O L L E C T I O N   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.applyAlbumSettings(catalog, coll, newSettings, remoteId, remoteUrl, collName)
    -- Write album settings to Lightroom published collection/set.
    -- remoteId, remoteUrl, collName will only be provided when updating newly created collections
    -- get existing settings
    local existingSettings = readAlbumSettings(coll)

    -- apply new album settings to the existing settings
    local updatedSettings = existingSettings or {}
    updatedSettings.albumDescription = newSettings.albumDescription or ""
    updatedSettings.albumPrivate = (newSettings.albumPrivate == true)

    local isSet = (coll:type() == "LrPublishedCollectionSet")
    catalog:withWriteAccessDo("Update Piwigo details on collection" .. (isSet and " set" or ""), function()
        if remoteId then
            coll:setRemoteId(remoteId)
        end
        if remoteUrl then
            coll:setRemoteUrl(remoteUrl)
        end
        if collName then
            coll:setName(collName)
        end
        if isSet then
            coll:setCollectionSetSettings(updatedSettings)
        else
            coll:setCollectionSettings(updatedSettings)
        end
    end)
end

-- ==========================================================
function pwFunctions.isSpecialCollection(name)
    -- check if a collection name corresponds to a special collection
    if string.sub(name, 1, 1) == "[" and string.sub(name, -1) == "]" then
        return true
    else
        return false
    end
end

-- ==========================================================
function pwFunctions.buildSpecialCollectionName(name)
    -- consistently build special collection name
    -- note that the special collection name format is "[Photos in collectionname ]" - space before the closing bracket is intentional
    local scName = "[Photos in " .. name .. " ]"
    return scName
end

-- ==========================================================
function pwFunctions.createSpecialCollections(propertyTable)
    -- create special collections to allow photos to be published to Piwigo albums with sub albums
    -- for each publishedCollectionSet look for child collection with name format
    -- [Photos in collectionname]
    -- if missing, create it using the same remoteId as the publishedCollectionSet uses

    log:info("pwFunctions.createSpecialCollections")

    local catalog = LrApplication.activeCatalog()
    local allSets = {}

    -- getPublishService to get reference to this publish service - returned in propertyTable._service
    local rv, publishService = pwFunctions.getPublishService(propertyTable)
    if not rv then
        utils.handleError(
            "Error in pwFunctions.createSpecialCollections: Cannot find Piwigo publish service for host/user.")
        return false
    end
    publishService = propertyTable._service
    if not publishService then
        utils.handleError("pwFunctions.createSpecialCollections: Piwigo publish service is nil.")
        return false
    end

    -- get all publishedcollectionsets in this publish service
    pwFunctions.recursePubCollectionSets(publishService, allSets)
    if #allSets == 0 then
        LrDialogs.message("Create Special Collections", "No collection sets found so no special collections created")
        return false
    end


    LrFunctionContext.callWithContext("Create Special Collections", function(context)
        local progressScope = LrDialogs.showModalProgressDialog({
            title = "Create Special Collections - " .. #allSets .. " to process",
            caption = "Starting...",
            width = 300,
            cannotCancel = false,
            functionContext = context,
        })

        for s, thisSet in pairs(allSets) do
            if progressScope:isCanceled() then
                break
            end
            progressScope:setCaption("Processed " .. s .. " of " .. #allSets)
            progressScope:setPortionComplete(s, #allSets)

            local remoteId = thisSet:getRemoteId()
            local name = thisSet:getName()
            local scName = pwFunctions.buildSpecialCollectionName(name)
            local scColl = pwFunctions.createPublishCollection(catalog, publishService, propertyTable, scName, remoteId,
                thisSet)
            if scColl == nil then
                LrDialogs.message("Failed to create special collection for " .. name, "", "warning")
            end
        end
        progressScope:setCaption("Done")
        progressScope:setPortionComplete(1, 1)
        progressScope:done()
    end)

    LrDialogs.message("Create Special Collections", string.format("%s collection sets processed", #allSets))
    return true
end

-- ==========================================================
function pwFunctions.createPublishCollectionSet(catalog, publishService, propertyTable, name, remoteId, parentSet)
    -- pwFunctions.createPublishCollectionSet(catalog, useService, publishSettings, selCollName, catId, selColParent)
    -- create new publish collection set or return existing
    log:info("createPublishCollectionSet - " .. name .. ", " .. remoteId)
    local newColl
    catalog:withWriteAccessDo("Create PublishedCollectionSet ", function()
        newColl = publishService:createPublishedCollectionSet(name, parentSet, true)
    end)
    -- add remoteids and urls to collection
    -- local metaData = {}
    -- metaData.name = name
    -- metaData.remoteId = remoteId
    -- pwFunctions.setCollectionDets(catalog, propertyTable, newCollSet, parentSet, metaData)
    pwFunctions.setCollectionDets(newColl, catalog, propertyTable, name, remoteId, parentSet)

    return newColl
end

-- ==========================================================
function pwFunctions.createPublishCollection(catalog, publishService, propertyTable, name, remoteId, parentSet)
    -- create new publish collection or return existing

    local newColl
    catalog:withWriteAccessDo("Create PublishedCollection ", function()
        newColl = publishService:createPublishedCollection(name, parentSet, true)
    end)

    -- add remoteids and urls to collection
    pwFunctions.setCollectionDets(newColl, catalog, propertyTable, name, remoteId, parentSet)

    return newColl
end

-- ==========================================================
function pwFunctions.setCollectionDets(thisCollorSet, catalog, propertyTable, name, remoteId, parentSet)
    -- Add Piwigo details (remoteId, remoteUrl) and name, parent to the collection or collection set

    catalog:withWriteAccessDo("Add Piwigo details to collection", function()
        thisCollorSet:setRemoteId(remoteId)
        thisCollorSet:setRemoteUrl(propertyTable.host .. "/index.php?/category/" .. remoteId)
        thisCollorSet:setName(name)
        thisCollorSet:setParent(parentSet)
    end)

    return true
end

-- ==========================================================
function pwFunctions.createCollection(propertyTable, node, parentNode, isLeafNode, statusData)
    -- Create a PublishedCollection or PublishedCollectionSet for a Piwigo
    -- album (node), or update/upgrade an existing one. isLeafNode tells us
    -- whether this album currently has child albums (false) or not (true).
    -- part of import albums functionality
    local catalog = LrApplication.activeCatalog()
    local stat = statusData
    if not stat.errors then
        stat.errors = 0
    end
    if not stat.collectionSets then
        stat.collectionSets = 0
    end
    if not stat.collections then
        stat.collections = 0
    end
    log:info("createCollection for node " .. node.id .. ", " .. node.name)

    local rv = pwFunctions.getPublishService(propertyTable)
    if not rv then
        stat.errors = stat.errors + 1
        utils.handleError("Error in createCollection: Cannot find Piwigo publish service for host/user.")
        return stat
    end
    local publishService = propertyTable._service
    if not publishService then
        stat.errors = stat.errors + 1
        utils.handleError("Error in createCollection: Piwigo publish service is nil.")
        return stat
    end

    -- resolve parent collection/set
    local parentColl
    if parentNode == "" then
        parentColl = publishService
    else
        parentColl = pwFunctions.recursivePubCollectionSearchByRemoteID(publishService, parentNode.id)
    end
    if not parentColl then
        stat.errors = stat.errors + 1
        utils.handleError("Error in createCollection: No parent collection for " .. node.name)
        return stat
    end

    local remoteId = node.id
    local collName = node.name
    local collDescription = node.comment or ""
    local collStatus = node.status or "public"
    local remoteUrl = pwFunctions.buildRemoteUrl(propertyTable.host, remoteId)
    local existingColl = pwFunctions.recursivePubCollectionSearchByRemoteID(publishService, remoteId)
    local rtnColl

    if not existingColl then
        -- Brand new node -- parent must be able to hold children.
        if parentColl and parentColl:type() ~= "LrPublishedCollectionSet" and parentColl:type() ~= "LrPublishService" then
            stat.errors = stat.errors + 1
            utils.handleError("Error in createCollection: Parent collection for " ..
                collName .. " is " .. parentColl:type() .. " - can't create child collection")
            return stat
        end

        local isSet = not isLeafNode
        local kind = isSet and "PublishedCollectionSet" or "PublishedCollection"

        log:info("createCollection - creating " .. kind .. " " .. collName .. " under parent " .. (parentColl and parentColl:getName() or ""))

        local newColl
        catalog:withWriteAccessDo("Create " .. kind, function()
            if isSet then
                newColl = publishService:createPublishedCollectionSet(collName, parentColl, true)
            else
                newColl = publishService:createPublishedCollection(collName, parentColl, true)
            end
        end)

        if not newColl then
            stat.errors = stat.errors + 1
            utils.handleError("Error in createCollection: Failed to create " .. kind ..
                " " .. collName .. " under parent " .. (parentColl and parentColl:getName() or ""))
            return stat
        end

        local settings = buildAlbumSettings(readAlbumSettings(newColl), collDescription, collStatus, propertyTable)
        pwFunctions.applyAlbumSettings(catalog, newColl, settings, remoteId, remoteUrl, collName)

        if isSet then
            stat.collectionSets = stat.collectionSets + 1
        else
            stat.collections = stat.collections + 1
        end
        rtnColl = newColl
    else
        -- Node already published. May need upgrading Collection -> CollectionSet
        -- if it has gained child albums since it was last created.

        if existingColl:type() == "LrPublishedCollection" and not isLeafNode then
            log:info("createCollection - converting existing PublishedCollection " ..
                existingColl:getName() .. " to PublishedCollectionSet")
            local newCollSet = pwFunctions.convertCollectionToSet(catalog, publishService, existingColl, true)
            if not newCollSet then
                stat.errors = stat.errors + 1
                error("Failed to convert collection to collection set")
            end
            existingColl = newCollSet
        end
        local albumSettings = readAlbumSettings(existingColl)
        local newsettings = buildAlbumSettings(albumSettings, collDescription, collStatus, propertyTable)
        pwFunctions.applyAlbumSettings(catalog, existingColl, newsettings, nil, nil, nil)

        rtnColl = existingColl
        stat.existing = stat.existing + 1
    end

    return stat, rtnColl
end

-- ==========================================================
function pwFunctions.convertCollectionToSet(catalog, publishService, selectedCollection, silent)
    -- Converts a selected collection to a collection set with a specialCollection for any photos in it
    -- Returns the parent collection set or nil if not found.

    if selectedCollection == nil then
        log:info("convertCollectionToSet - No collection selected.")
        if not silent then
            LrDialogs.message("No collection selected.", "", "warning")
        end

        return false
    end

    if selectedCollection:type() ~= "LrPublishedCollection" then
        log:info("convertCollectionToSet - Selected item is a " .. selectedCollection.type() .. " - must be a published collection.")
        if not silent then
            LrDialogs.message("Selected item is not a published collection.", "", "warning")
        end
        return false
    end
    local publishSettings = publishService:getPublishSettings()
    local selCollName = selectedCollection:getName()
    local selColParent = selectedCollection:getParent()
    local catId = selectedCollection:getRemoteId()

    -- rename selected collection to special collection name

    local newName = pwFunctions.buildSpecialCollectionName(selCollName)
    local rv = pwFunctions.setCollectionDets(selectedCollection, catalog, publishSettings, newName, catId, selColParent)


    -- now create the new collection set using the original collection name
    local newCollSet = pwFunctions.createPublishCollectionSet(catalog, publishService, publishSettings, selCollName, catId,
        selColParent)
    if not newCollSet then
        log:info("convertCollectionToSet - Can't create new collection set " .. selCollName)
        if not silent then
            LrDialogs.message("CollToSet - Can't create new collection set " .. selCollName, "", "warning")
        end
        return false
    end

    rv = pwFunctions.setCollectionDets(selectedCollection, catalog, publishSettings, newName, catId, newCollSet)

    return newCollSet
end

-- ==========================================================
function pwFunctions.findPhotoInCollectionSet(pubcollectionObject, selPhoto)
    -- recursivly search published collection set hierarchy for a photo and return publishedphoto object

    --log:info("pwFunctions.findPhotoInCollectionSet - pubcollectionObject " .. pubcollectionObject:getName() .. ", selPhoto " .. selPhoto.localIdentifier)

    if pubcollectionObject:type() == "LrPublishedCollection" then
        --log:info("pwFunctions.findPhotoInCollectionSet - searching in LrPublishedCollection " .. pubcollectionObject:getName())
        -- publishedcollection - look for photo
        local publishedPhotos = pubcollectionObject:getPublishedPhotos()
        local thisPubPhoto = nil
        for p, pubPhoto in pairs(publishedPhotos) do
            local thisPhoto = pubPhoto:getPhoto()
            if thisPhoto.localIdentifier == selPhoto.localIdentifier then
                thisPubPhoto = pubPhoto
                return thisPubPhoto
            end
        end
    end

    if pubcollectionObject:type() == "LrPublishedCollectionSet" then
        -- publishedcollectionset - Search child collections recursively
        if pubcollectionObject:getChildCollections() then
            --log:info("pwFunctions.findPhotoInCollectionSet - searching in child collections of " .. pubcollectionObject:getName())
            local childColls = pubcollectionObject:getChildCollections()
            if childColls then
                for _, childCol in ipairs(childColls) do
                    local thisPubPhoto = pwFunctions.findPhotoInCollectionSet(childCol, selPhoto)
                    if thisPubPhoto then
                        return thisPubPhoto
                    end
                end
            end
        end
        -- search child collection sets
        if pubcollectionObject:getChildCollectionSets() then
            --log:info("pwFunctions.findPhotoInCollectionSet - searching in child collection sets of " .. pubcollectionObject:getName())
            local childSets = pubcollectionObject:getChildCollectionSets()
            if childSets then
                for _, childSet in pairs(childSets) do
                    local thisPubPhoto = pwFunctions.findPhotoInCollectionSet(childSet, selPhoto)
                    if thisPubPhoto then
                        return thisPubPhoto
                    end
                end
            end
        end
    end
end

-- ==========================================================
function pwFunctions.recursePubCollectionSets(pubcollectionObject, allSets)
    -- Recursively search for all published collection sets

    if pubcollectionObject:type() == 'LrPublishedCollectionSet' then
        table.insert(allSets, pubcollectionObject)
    end

    -- Search child sets recursively
    if pubcollectionObject:getChildCollectionSets() then
        local collSets = pubcollectionObject:getChildCollectionSets()
        if collSets then
            for _, set in ipairs(collSets) do
                local thisSet = pwFunctions.recursePubCollectionSets(set, allSets)
            end
        end
    end
    return allSets
end

-- ==========================================================
function pwFunctions.recursivePubCollectionSearchByRemoteID(pubcollectionObject, findID)
    -- Recursively search for a published collection or published collection set matching a given remoteId (string or number)

    -- Check this pubcollectionObject if it has a remote ID (only if collNode is a collection or set)
    if pubcollectionObject:type() == 'LrPublishedCollection' or pubcollectionObject:type() == 'LrPublishedCollectionSet' then
        local thisID = pubcollectionObject:getRemoteId()
        if thisID == findID then
            return pubcollectionObject
        end
    end
    -- Search immediate child collections
    local children = pubcollectionObject:getChildCollections()
    if children then
        if children then
            for _, coll in ipairs(children) do
                local type = coll:type()
                local thisID = coll:getRemoteId()
                if thisID == findID then
                    -- this collection matches
                    return coll
                end
            end
        end
    end

    -- Search child sets recursively
    if pubcollectionObject:getChildCollectionSets() then
        local collSets = pubcollectionObject:getChildCollectionSets()
        if collSets then
            for _, set in ipairs(collSets) do
                local foundSet = pwFunctions.recursivePubCollectionSearchByRemoteID(set, findID)
                if foundSet then
                    -- this set matches
                    return foundSet
                end
            end
        end
    end
    -- nothing found
    return nil
end

-- ==========================================================
function pwFunctions.findPublishNodeByName(service, name)
    if not service or not name then
        return nil
    end
    return pwFunctions.recursiveSearch(service, utils.normaliseId(name))
end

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
function pwFunctions.buildNormalisedCollectionTables(publishService)
    -- builds tables of normalised collections for selected service
    local indexByPath, indexById = normalisePublishService(publishService)
    return indexByPath, indexById
end

-- ==========================================================
function pwFunctions.buildAlbumSummary(publishService)
    -- Recursively build a tree of collection sets and collections with photo counts.
    -- Returns a flat list of display nodes, each being either a "set" (parent) or "collection" (leaf).
    -- Set nodes include aggregated sub-totals. Collection nodes include individual counts.
    -- Returns: { nodes = { ... }, totals = {published, modified, new} }
    --   node fields: type ("set"|"collection"), name, path, depth, published, modified, new

    local nodes = {}
    local totals = { published = 0, modified = 0, new = 0 }

    local function countCollection(collection)
        local published, modified, new = 0, 0, 0
        local pubPhotos = collection:getPublishedPhotos()
        for _, pubPhoto in ipairs(pubPhotos) do
            local remoteId = pubPhoto:getRemoteId()
            if not remoteId or remoteId == "" then
                new = new + 1
            elseif pubPhoto:getEditedFlag() then
                modified = modified + 1
            else
                published = published + 1
            end
        end
        return published, modified, new
    end

    local function collectFromSet(collectionSet, path, depth)
        local name = collectionSet:getName()
        local fullPath = path ~= "" and (path .. " / " .. name) or name
        local setPub, setMod, setNew = 0, 0, 0
        local childNodes = {}

        -- Child collections
        local childColls = collectionSet:getChildCollections()
        if childColls then
            for _, coll in ipairs(childColls) do
                local p, m, n = countCollection(coll)
                if p > 0 or m > 0 or n > 0 then
                    table.insert(childNodes, {
                        type = "collection",
                        name = coll:getName(),
                        path = fullPath .. " / " .. coll:getName(),
                        depth = depth + 1,
                        published = p,
                        modified = m,
                        new = n,
                    })
                    setPub = setPub + p
                    setMod = setMod + m
                    setNew = setNew + n
                end
            end
        end

        -- Child sets (recursive)
        local childSets = collectionSet:getChildCollectionSets()
        if childSets then
            for _, childSet in ipairs(childSets) do
                local subNodes, sp, sm, sn = collectFromSet(childSet, fullPath, depth + 1)
                for _, node in ipairs(subNodes) do
                    table.insert(childNodes, node)
                end
                setPub = setPub + sp
                setMod = setMod + sm
                setNew = setNew + sn
            end
        end

        -- Only emit if this set has content
        local result = {}
        if setPub > 0 or setMod > 0 or setNew > 0 then
            -- Insert set header with sub-totals
            table.insert(result, {
                type = "set",
                name = name,
                path = fullPath,
                depth = depth,
                published = setPub,
                modified = setMod,
                new = setNew,
            })
            -- Then all children
            for _, node in ipairs(childNodes) do
                table.insert(result, node)
            end
        end

        return result, setPub, setMod, setNew
    end

    -- Root-level collections (no parent set)
    local childColls = publishService:getChildCollections()
    if childColls then
        for _, coll in ipairs(childColls) do
            local p, m, n = countCollection(coll)
            if p > 0 or m > 0 or n > 0 then
                table.insert(nodes, {
                    type = "collection",
                    name = coll:getName(),
                    path = coll:getName(),
                    depth = 0,
                    published = p,
                    modified = m,
                    new = n,
                })
                totals.published = totals.published + p
                totals.modified = totals.modified + m
                totals.new = totals.new + n
            end
        end
    end

    -- Root-level sets
    local childSets = publishService:getChildCollectionSets()
    if childSets then
        for _, set in ipairs(childSets) do
            local subNodes, sp, sm, sn = collectFromSet(set, "", 0)
            for _, node in ipairs(subNodes) do
                table.insert(nodes, node)
            end
            totals.published = totals.published + sp
            totals.modified = totals.modified + sm
            totals.new = totals.new + sn
        end
    end

    return { nodes = nodes, totals = totals }
end

-- ==========================================================
-- P I W I G O   C A T E G O R Y   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.pwCategoriesGetThis(propertyTable, thisCat)
    log:info("pwFunctions.pwCategoriesGetThis")
    local rv

    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            LrDialogs.message("pwFunctions.pwCategoriesGetThis - cannot connect to piwigo - ")
            return nil
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        LrDialogs.message("pwFunctions.pwCategoriesGetThis - user needs webmaster role ")
        return nil
    end

    -- return single category info from Piwigo
    if utils.nilOrEmpty(thisCat) then
        log:info("pwFunctions.pwCategoriesGetThis - thisCat is empty")
        return nil
    end
    -- use piwigoapi.pwCategoriesGet to get all categerioes under thisCat
    local allCats = {}
    rv, allCats = pwFunctions.pwCategoriesGet(effectivePT, tostring(thisCat))
    if not rv then
        log:info("pwFunctions.pwCategoriesGetThis - cannot get category " .. thisCat)
        return nil
    end
    if utils.nilOrEmpty(allCats) then
        log:info("pwFunctions.pwCategoriesGetThis - no categories found in piwigo for category " .. thisCat)
        return nil
    end
    -- go through allCats to find thisCat
    for _, cat in ipairs(allCats) do
        if tostring(cat.id) == tostring(thisCat) then
            return cat
        end
    end
    log:info("pwFunctions.pwCategoriesGetThis - cannot find category " .. thisCat .. " in returned categories")
    return nil
end

-- ==========================================================
function pwFunctions.pwCategoriesGet(propertyTable, thisCat)
    -- get list of categories from Piwigo
    -- if thisCat is set then return this category and children, otherwise all categories
    log:info("pwFunctions.pwCategoriesGet")
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    local params = { {
        name = "recursive",
        value = "true"
    } }
    if not (utils.nilOrEmpty(thisCat)) then
        table.insert(params, {
            name = "cat_id",
            value = tostring(thisCat)
        })
    end
    local fullResponse = pwAPI.categories_getAdminList(host, apikey, params)
    if fullResponse.status == "error" then
        LrDialogs.message("Cannot get categories from Piwigo - ", (fullResponse.errorMessage or "Unknown error"))
        return false, nil
    elseif fullResponse.status == "ok" then
        if fullResponse.response.stat == "ok" then
            local allCats = fullResponse.response.result.categories
            return true, allCats
        else
            LrDialogs.message("Cannot get categories from Piwigo - ", (fullResponse.errorMessage or "Unknown error"))
            return false, nil
        end
    else
        LrDialogs.message("Unexpected response from Piwigo - ", (fullResponse.errorMessage or "Unknown error"))
        return false, nil
    end
end

-- ==========================================================
function pwFunctions.pwCategoriesMove(propertyTable, info, thisCat, newParentCat, callStatus)
    -- move piwigo categeory to a different parent using pwg.categories.move

    callStatus.status = false
    callStatus.statusMsg = ""
    local rv

    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            LrDialogs.message("pwFunctions.pwCategoriesMove - cannot connect to piwigo - ")
            return callStatus
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions:pwCategoriesMove - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to reorder albums"
        return callStatus
    end
    log:info("pwFunctions.pwCategoriesMove - checking parent category exists")
    -- check parent category exists
    -- newCat of 0 means move to root so no parent album

    if newParentCat ~= 0 then
        local checkCats
        rv, checkCats = pwFunctions.pwCategoriesGet(effectivePT, tostring(newParentCat))
        if utils.nilOrEmpty(checkCats) then
            callStatus.statusMsg = "pwFunctions:pwCategoriesMove - Cannot find parent category " .. newParentCat .. " in Piwigo"
            return callStatus
        end
    end

    -- move album on piwigo
    local params = { {
        name = "category_id",
        value = tostring(thisCat)
    }, {
        name = "parent",
        value = newParentCat
    } }

    local fullResponse = pwAPI.categories_move(host, apikey, params)

    if fullResponse and fullResponse.status == "ok" then
        callStatus.status = true
        callStatus.statusMsg = ""
    else
        callStatus.status = false
        callStatus.statusMsg = fullResponse.errorMessage or "Unknown error"
    end
    return callStatus
end

-- ==========================================================
function pwFunctions.pwCategoriesAdd(propertyTable, info, metaData, callStatus)
    -- create new pwigo category

    callStatus.status = false
    local status, statusDes
    local rv, errorMessage
    -- get parent collection for publishedCollection
    -- if root then create new category with no parent otherwise use remote id for pareent

    -- use pwg.categories.add
    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv, errorMessage = pwFunctions.checkConnection(effectivePT)
        if not rv then
            LrDialogs.message("pwFunctions.pwCategoriesAdd - cannot connect to Piwigo - " .. (errorMessage or "unknown error"))
            return nil
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions:pwCategoriesAdd - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to add albums"
        return callStatus
    end

    local name = metaData.name or ""
    local description = metaData.description or ""
    local albumstatus = metaData.status or "public"

    local params = { {
        name = "name",
        value = name
    }, {
        name = "status",
        value = albumstatus
    } }

    if propertyTable.syncAlbumDescriptions then
        table.insert(params, {
            name = "comment",
            value = description
        })
    end
    if metaData.parentCat ~= "" then
        table.insert(params, {
            name = "parent",
            value = metaData.parentCat
        })
    end
    local fullResponse = pwAPI.categories_add(host, apikey, params)

    if fullResponse and fullResponse.status == "ok" then
        callStatus.status = true
        callStatus.statusMsg = ""
        callStatus.newCatId = fullResponse.response.result.id
        callStatus.albumURL = pwFunctions.buildRemoteUrl(effectivePT.host, callStatus.newCatId)
    else
        callStatus.status = false
        callStatus.statusMsg = fullResponse.errorMessage or "Unknown error"
    end
    return callStatus
end

-- ==========================================================
function pwFunctions.pwCategoriesDelete(propertyTable, info, metaData, callStatus)
    -- delete category on Piwigo using pwg.categories.delete

    callStatus.status = false
    local status, statusDes
    local rv

    local checkCats
    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            LrDialogs.message("pwFunctions.pwCategoriesDelete - cannot connect to piwigo - ")
            return nil
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions:pwCategoriesDelete - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to delete albums"
        return callStatus
    end

    -- Check that collection exists as an album on Piwigo
    rv, checkCats = pwFunctions.pwCategoriesGet(effectivePT, metaData.catToDelete)
    if not rv then
        callStatus.statusMsg = 'Delete Album - cannot check album exists on piwigo at ' .. effectivePT.host
        return callStatus
    end

    if utils.nilOrEmpty(checkCats) then
        -- if album is missing from Piwigo we can still go ahead and delete collection on LrC
        -- so set callStatus.status to true
        callStatus.status = true
        callStatus.statusMsg = 'Delete Album - Album does not exist on piwigo at ' .. effectivePT.host
        return callStatus
    end
    -- delete album on piwigo
    -- parameters for POST
    -- photo_deletion_mode can be:
    --      "no_delete" (may create orphan photos),
    --      "delete_orphans" (default mode, only deletes photos linked to no other album)
    --      "force_delete" (delete all photos, even those linked to other albums)
    --
    local params = { {
        name = "category_id",
        value = metaData.catToDelete
    }, {
        name = "photo_delete_mode",
        value = "delete_orphans"
    } }
    local fullResponse = pwAPI.categories_delete(host, apikey, params)
    if fullResponse and fullResponse.status == "ok" then
        callStatus.status = true
        callStatus.statusMsg = ""
    else
        callStatus.status = false
        callStatus.statusMsg = fullResponse.errorMessage or "Unknown error"
    end
    return callStatus
end

-- ==========================================================
function pwFunctions.pwCategoriesSetinfo(propertyTable, metaData)
    -- function pwFunctions.pwCategoriesSetinfo(propertyTable, info, metaData)
    -- Set info on category - change name etc

    log:info("pwFunctions.pwCategoriesSetinfo")
    local callStatus = {}
    callStatus.status = false
    callStatus.statusMsg = ""
    local rv

    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            LrDialogs.message("pwFunctions.pwCategoriesSetinfo - cannot connect to piwigo - ")
            callStatus.statusMsg = "Cannot connect to Piwigo"
            return callStatus
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions:pwCategoriesSetinfo - User needs webmaster role on piwigo gallery at " .. effectivePT.host .. " to set category info"
        return callStatus
    end
    -- log:info("pwFunctions.pwCategoriesSetinfo - metadata=" .. utils.serialiseVar(metaData))
    local remoteId = metaData.remoteId
    local name = metaData.name or ""
    local description = metaData.description or ""
    local status = metaData.status or "public"
    local imageOrder = metaData.imageOrder or ""


    local params = { {
        name = "category_id",
        value = tostring(remoteId)
    } }
    if name ~= "" then
        table.insert(params, {
            name = "name",
            value = name
        })
    end

    if effectivePT.syncAlbumDescriptions then
        table.insert(params, {
            name = "comment",
            value = description
        })
    end
    table.insert(params, {
        name = "status",
        value = status
    })

    if imageOrder ~= "" then
        if pwFunctions.hasPiwigoPublishServerPlugin(effectivePT) then
            table.insert(params, {
                name = "image_order",
                value = imageOrder
            })
        else
            log:info("pwFunctions.pwCategoriesSetinfo - image_order requested but server plugin not available")
        end
    end

    local fullResponse = pwAPI.categories_setInfo(host, apikey, params)
    if fullResponse and fullResponse.status == "ok" then
        callStatus.status = true
        callStatus.statusMsg = ""
    else
        callStatus.status = false
        callStatus.statusMsg = fullResponse.errorMessage or "Unknown error"
    end
    return callStatus
end

-- ==========================================================
-- Calls the server-side companion plugin's dedicated method to set image_order
-- for an album. Unlike pwCategoriesSetinfo, this method is always explicitly
-- handled by the plugin, so success guarantees the DB was updated.
function pwFunctions.pwCategoriesSetSortOrder(propertyTable, categoryId, imageOrder)
    log:info("pwFunctions.pwCategoriesSetSortOrder - categoryId=" .. tostring(categoryId) ..
        " imageOrder=" .. tostring(imageOrder))
    local callStatus = { status = false, statusMsg = "" }
    local rv
    -- check connection to piwigo
    -- check connection to piwigo
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            LrDialogs.message("pwFunctions.pwCategoriesSetSortOrder - cannot connect to piwigo - ")
            return nil
        end
    end

    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        callStatus.statusMsg = "pwFunctions:pwCategoriesSetSortOrder - User needs webmaster role on piwigo gallery at " ..
            effectivePT.host .. " to set category sort order"
        return callStatus
    end

    local params = {

        { name = "category_id", value = tostring(categoryId) },
        { name = "image_order", value = tostring(imageOrder) },

    }
    local fullResponse = pwAPI.companion_categories_setSortOrder(host, apikey, params)
    if fullResponse and fullResponse.status == "ok" then
        callStatus.status = true
        callStatus.statusMsg = ""
    else
        callStatus.status = false
        callStatus.statusMsg = fullResponse.errorMessage or "Unknown error"
    end
    return callStatus
end

-- ==========================================================
function pwFunctions.pwCategoryStatusChange(catalog, publishService, propertyTable, metaData)
    log:info("pwFunctions.pwCategoryStatusChange")
    -- handle category status change on Piwigo
    -- on change of permissions, Piwigo cascades new permissions to parent/sibling categories
    -- This function reflects those changes in the collection/set settings of this publish service
    -- For a given category, this function updates its status and cascades the changes to related categories in the local collection/set settings.
    -- see (https://doc.piwigo.org/organizing-albums/permissions-and-album-visibility/#managing-album-access-in-bulk-public-private)

    local callStatus = {
        status = false,
        statusMsg = ""
    }

    local remoteId = metaData.remoteId
    -- refresh category hierarchy after status change
    local rv, allCats = pwFunctions.pwCategoriesGet(propertyTable, "")
    if not rv then
        utils.handleError('pwFunctions.pwCategoryStatusChange- cannot get categories from piwigo',
            "Error: Cannot get categories from Piwigo server.")
        callStatus.statusMsg = "Cannot get categories from Piwigo"
        return callStatus
    end
    if utils.nilOrEmpty(allCats) then
        utils.handleError('pwFunctions.pwCategoryStatusChange - no categories found in piwigo',
            "Error: No categories found in Piwigo server.")
        callStatus.statusMsg = "No categories found in Piwigo"
        return callStatus
    end

    -- build hierarchical table of categories
    local catHierarchy = buildCatHierarchy(allCats)
    -- now find the tree for this remoteId
    local thisTree = nil
    for _, rootNode in ipairs(catHierarchy) do
        local foundInTree = findCatTreeByID(rootNode, remoteId)
        if foundInTree then
            thisTree = rootNode
            break
        end
    end
    --log:info("Looking for category tree containing album with remoteId=" .. tostring(remoteId))
    --log:info("Found category tree: " .. utils.serialiseVar(thisTree))
    if thisTree and type(thisTree) == "table" then
        -- reset local collection/sets settings for this category tree
        log:info("Resetting local collection/sets settings for category tree containing remoteId=" .. tostring(remoteId))
        local function flattenTree(node, result, parentId)
            -- flatten the category tree into a list of nodes
            result = result or {}
            result[#result + 1] = {
                id       = node.id,
                name     = node.name,
                status   = node.status,
                comment  = node.comment,
                parentId = parentId,
            }
            for _, child in ipairs(node.children or {}) do
                flattenTree(child, result, node.id)
            end
            return result
        end

        local flatTree = flattenTree(thisTree)
        LrFunctionContext.callWithContext("Update Collection", function(context)
            local progressScope = LrDialogs.showModalProgressDialog({
                title = "Cascading Status Changes  - " .. #flatTree .. " to process",
                caption = "Starting...",
                width = 300,
                cannotCancel = true,
                functionContext = context,
            })

            for i, node in ipairs(flatTree) do
                progressScope:setCaption("Processing number " .. i .. " - " .. node.name)

                progressScope:setPortionComplete(i, #flatTree)
                -- force current Piwigo status on the local collection/set to match the server status
                local thisCollorSet = pwFunctions.recursivePubCollectionSearchByRemoteID(publishService, node.id)
                if thisCollorSet then
                    --log:info("Resetting settings for collection/set corresponding to categoryId=" .. tostring(node.id))
                    local albumSettings = {}
                    albumSettings.albumDescription = node.comment or ""
                    albumSettings.albumPrivate = (node.status == "private")
                    -- apply album settings
                    pwFunctions.applyAlbumSettings(catalog, thisCollorSet, albumSettings, nil, nil, nil)
                end
            end
            progressScope:setCaption("Done")
            progressScope:setPortionComplete(1, 1)
            progressScope:done()
        end)
    else
        utils.handleError('pwFunctions.pwCategoryStatusChange - cannot locate category tree for remoteId=' .. tostring(remoteId),
            "Error: Cannot locate category tree for remoteId=" .. tostring(remoteId))
        callStatus.statusMsg = "Cannot locate category tree for remoteId=" .. tostring(remoteId)
        return callStatus
    end

    callStatus.status = true
    callStatus.statusMsg = "Category status change handled successfully"
    return callStatus
end

-- ==========================================================
-- C O M M E N T   F U N C T I O N S
-- ==========================================================
-- ==========================================================
function pwFunctions.getCommentInfos(propertyTable)
    -- return output from pwg.userComments.getList
    -- primarily used to check if comments are enabled on this Piwigo host
    log:info("pwFunctions.getCommentInfos")
    local rtnStatus = {}
    rtnStatus.status = false
    rtnStatus.commentsEnabled = false

    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    local params = {}

    local fullResponse = pwAPI.user_comments_getList(host, apikey, params)

    if fullResponse.status == "ok" then
        rtnStatus.status = true
        rtnStatus.commentsEnabled = true
        rtnStatus.summary = fullResponse.response.result.summary
        rtnStatus.comments = fullResponse.response.result.comments
        log:info("pwFunctions.getComments - comments are enabled")
    else
        rtnStatus.message = fullResponse.errorMessage or "Unknown error"
    end
    return rtnStatus
end

-- ==========================================================
function pwFunctions.pwCheckComments(publishSettings)
    -- check if Piwigo has comments enabled
    -- use pwg.userComments.getList
    log:info("pwFunctions.pwCheckComments")

    local callStatus = {}
    local pwCommentsEnabled = false
    callStatus = pwFunctions.getCommentInfos(publishSettings)
    if callStatus.status then
        if callStatus.commentsEnabled then
            pwCommentsEnabled = true
        end
    end

    return pwCommentsEnabled
end

-- ==========================================================
function pwFunctions.getComments(publishSettings, metaData)
    -- get comments for photo from Piwigo
    local rv
    local effectivePT, originalPT = utils.getEffectivePropertyTable(publishSettings)
    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            LrDialogs.message("pwFunctions.getComments - cannot connect to piwigo - ")
            return nil
        end
    end



    -- check role is admin level
    if effectivePT.userStatus ~= "webmaster" then
        LrDialogs.message("pwFunctions.getComments - user needs webmaster role ")
        return nil
    end


    local remoteId = metaData.remoteId
    local rtnStatus = pwFunctions.checkPhoto(publishSettings, remoteId)

    local rtnComments = {}
    if rtnStatus.status then
        local imageDets = rtnStatus.imageDets
        rtnComments = imageDets.comments
    end

    return rtnComments
end

-- *************************************************
function pwFunctions.addComment(publishSettings, metaData)
    log:info("pwFunctions.addComment")
    -- use pwg.images.addComment
    local rv
    -- check connection to piwigo
    --if not (publishSettings.Connected) then
    local effectivePT, originalPT = utils.getEffectivePropertyTable(publishSettings)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    if not (effectivePT.Connected) then
        rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            LrDialogs.message("pwFunctions.addComment - cannot connect to piwigo - ")
            return nil
        end
    end

    -- get antispam token from image details (unique for each image)
    local rtnStatus = pwFunctions.checkPhoto(publishSettings, metaData.remoteId)
    if not rtnStatus.status then
        log:info("pwFunctions.addComment - unanble to retrieve token\n" ..
            utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))
        return false
    end
    local imageDets = rtnStatus.imageDets

    if (not imageDets.comment_post) then
        log:info("pwFunctions.addComment - metaData\n" .. utils.serialiseVar(imageDets))
        LrDialogs.message("Unable to add comment - are comments enabled on " .. publishSettings.host .. "?")
        return false
    end
    local author = imageDets.comment_post.author or ""
    local key = imageDets.comment_post.key or ""

    -- sanity check metaData
    if utils.nilOrEmpty(metaData.remoteId) then
        log:info("pwFunctions.addComment - metaData\n" .. utils.serialiseVar(metaData))
        return false
    end
    if utils.nilOrEmpty(metaData.comment) then
        log:info("pwFunctions.addComment - metaData\n" .. utils.serialiseVar(metaData))
        return false
    end
    if utils.nilOrEmpty(author) then
        log:info("pwFunctions.addComment - missing author\n" ..
            utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))
        return false
    end
    if utils.nilOrEmpty(key) then
        log:info("pwFunctions.addComment - missing key\n" ..
            utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))
        return false
    end
    -- Piwigo antispam forces a delay between the key being created and used
    -- Extract delay from key
    local ts, delay = key:match("^([^:]+):([^:]+):")
    delay = tonumber(delay)
    if not delay then
        log:info("pwFunctions.addComment - unexpected ephemeral key format\n" .. utils.serialiseVar(imageDets))
        return false
    end
    local sleepSeconds = math.ceil(delay) + 1
    LrTasks.sleep(sleepSeconds)

    -- now update Piwigo
    local params = {
        { name = "method",   value = "pwg.images.addComment" },
        { name = "image_id", value = tostring(metaData.remoteId) },
        { name = "author",   value = author },
        { name = "content",  value = metaData.comment },
        { name = "key",      value = key },
    }
    local fullResponse = pwAPI.images_addComment(host, apikey, params)

    if fullResponse.status == "error" then
        LrDialogs.message("Unable to add comment - " .. fullResponse.errorMessage)
    else
        LrDialogs.message("Comment added to Piwigo")
    end

    return true
end

-- ==========================================================
-- P U B L I S H   S E R V I C E   F U N C T I O N S
-- ==========================================================

-- *************************************************
function pwFunctions.getPublishServicesForPlugin(pluginID)
    -- Helper to get all publish service connections for this plugin
    local catalog = LrApplication.activeCatalog()
    local services = catalog:getPublishServices() or {}
    local myServices = {}

    for _, s in ipairs(services) do
        if s:getPluginId() == pluginID then
            table.insert(myServices, s)
        end
    end
    return myServices
end

-- *************************************************
function pwFunctions.getPublishService(propertyTable)
    -- get reference to publish service matching name, host and userName in propertyTable
    local catalog = LrApplication.activeCatalog()
    local services = catalog:getPublishServices()
    local thisService = nil
    local foundService = false
    local thisHost = propertyTable.host
    local thisUser = propertyTable.userName
    local thisName = propertyTable.LR_publish_connectionName

    for _, s in ipairs(services) do
        local pluginSettings = s:getPublishSettings()
        local pluginID = s:getPluginId()
        local pluginName = s:getName()
        local pluginHost = pluginSettings.host or ""
        local pluginUser = pluginSettings.userName or ""
        if (pluginName == thisName) and (pluginHost == thisHost) and (pluginUser == thisUser) then
            thisService = s
            foundService = true
            break
        end
    end
    propertyTable._service = thisService -- store a reference for button callbacks
    return foundService, thisService
end

-- ==========================================================
function pwFunctions.findPhotoInService(thisPublihsedCollection, publishService, lrPhoto)
    -- return all occurrences of lrPhoto in publisher

    local foundPhoto = false
    local photoDetails = {}
    local targetPhotoId = lrPhoto.localIdentifier
    local targetCollectionId = thisPublihsedCollection.localIdentifier

    -- Internal helper to recurse through collections and sets
    local function searchInContainer(container)
        local children = {}
        -- Get children
        if container.getChildCollections then
            children = container:getChildCollections()
        end
        for _, child in ipairs(children) do
            if child:type() == "LrPublishedCollection" then
                -- Search within this specific collection
                local pubPhotos = child:getPublishedPhotos()
                for _, pubPhoto in ipairs(pubPhotos) do
                    -- Compare the LrPhoto objects
                    local childLrPhoto = pubPhoto:getPhoto()
                    if childLrPhoto.localIdentifier == targetPhotoId then
                        foundPhoto = true
                        table.insert(photoDetails, {
                            publishedCollection = child,
                            publishedPhoto = pubPhoto
                        })
                    end
                end
            elseif child:type() == "LrPublishedCollectionSet" then
                -- Recurse into the set
                searchInContainer(child)
            end
        end
    end

    -- Start the search from the top level of the service
    searchInContainer(publishService)

    return foundPhoto, photoDetails
end

-- ==========================================================
function pwFunctions.sanityCheckAndFixURL(url)
    if utils.nilOrEmpty(url) then
        utils.handleError('sanityCheckAndFixURL: URL is empty', "Error: Piwigo server URL is empty.")
        return false
    end
    -- local sanitizedURL = string.match(url, "^https?://[%w%.%-]+[:%d]*")
    local sanitizedURL = url:gsub("/$", "")
    if sanitizedURL then
        if string.len(sanitizedURL) == string.len(url) then
            log:info('sanityCheckAndFixURL: URL is completely sane.')
            url = sanitizedURL
        else
            log:info('sanityCheckAndFixURL: Fixed URL: removed trailing paths.')
            url = sanitizedURL
        end
    elseif not string.match(url, "^https?://") then
        utils.handleError('sanityCheckAndFixURL: URL is missing protocol (http:// or https://).')
    else
        utils.handleError('sanityCheckAndFixURL: Unknown error in URL')
    end

    return url
end

-- ==========================================================
-- C O N N E C T I O N   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.checkConnection(propertyTable)
    -- log:info('pwFunctions:checkConnection - Checking connection - propertyTable: ' .. utils.serialiseVar(propertyTable))
    local errorMessage
    if utils.nilOrEmpty(propertyTable.PWP_apiKey) or utils.nilOrEmpty(propertyTable.userName) then
        errorMessage = "Error: Piwigo server Username or API key is empty."
        log:info('pwFunctions:checkConnection - missing Username or API key', errorMessage)
        return false, errorMessage
    end
    -- set default connection name if blank
    if not (propertyTable.LR_publish_connectionName) or propertyTable.LR_publish_connectionName == "" then
        propertyTable.LR_publish_connectionName = propertyTable.userName .. "@" .. propertyTable.host
    end

    local rv = pwFunctions.pwConnect(propertyTable)

    return rv, nil
end

-- ==========================================================
function pwFunctions.pwConnect(propertyTable)
    -- set up connection to piwigo database
    log:info("pwFunctions.pwConnect")

    local rv = pwGetSessionStatus(propertyTable)
    if not rv then
        return false
    end

    -- now check if piwigo publish plugin is available
    local pluginDetected, pluginVersion = pwFunctions.hasPiwigoPublishServerPlugin(propertyTable, true)


    local serverKey = propertyTable.LR_publish_connectionName or propertyTable.piwigoUrl

    if not pluginDetected and prefs.ServerPluginCheck and not serverWarnShown[serverKey] then
        log:info("pwFunctions.pwConnect - Piwigo publish plugin not available")
        -- piwigo server side plugin not available - warn user but continue as they can still use publish service just without some features
        LrDialogs.message("Piwigo publish plugin not available",
            "Some features of this plugin require the Piwigo publish companion plugin to be installed and activated on your Piwigo server. You can still use the publish service without the plugin but some features will not be available. Please check the plugin documentation on github for more details.")
        serverWarnShown[serverKey] = true
    end
    propertyTable.ServerPluginAvailable = pluginDetected
    propertyTable.ServerPluginStatus = pluginDetected and
        "Server plugin: piwigoPublish-lrc-plugin version " .. pluginVersion.major .. "." .. pluginVersion.minor .. "." .. pluginVersion.revision .. " detected" or
        "Server plugin: not detected"

    return true
end

-- ==========================================================
function pwFunctions.ConnectionChange(propertyTable)
    log:info('pwFunctions.ConnectionChange')

    --local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)

    propertyTable.ConStatus = "Not Connected"
    propertyTable.ServerPluginStatus = "Server plugin: unknown"
    propertyTable.ServerPluginAvailable = false
    propertyTable.piwigoPublishServerPluginAvailable = nil
    propertyTable.Connected = false
    propertyTable.ConCheck = true
    propertyTable.userStatus = ""
    propertyTable.pwVersion = nil


    if (propertyTable.savedHost ~= propertyTable.host) or (propertyTable.savedUsername ~= propertyTable.userName) then
        propertyTable.unsavedConnectionChanges = true
    end
end

-- ==========================================================
function pwFunctions.checkAdmin(propertyTable)
    local rv
    local callStatus = {}
    callStatus.status = false
    callStatus.statusMsg = ""
    -- check connection to piwigo
    if not (propertyTable.Connected) then
        rv = pwFunctions.checkConnection(propertyTable)
        if not rv then
            callStatus.statusMsg = 'pwFunctions.checkAdmin - cannot connect to piwigo'
            return callStatus
        end
    end

    -- check role is admin level
    if propertyTable.userStatus == "webmaster" then
        callStatus.status = true
    end
    return callStatus
end

-- ==========================================================
function pwFunctions.getVersion(propertyTable)
    -- call pwg.getVersion to get the Piwigo version
    local versionInfo = {}
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)

    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    local params = {}

    local fullResponse = pwAPI.getVersion(host, apikey, params)
    if fullResponse.status == "ok" then
        versionInfo.version = fullResponse.response.result
        versionInfo.errormessage = nil
    else
        versionInfo.version = nil
        versionInfo.errormessage = "API Error: " .. (fullResponse.errorMessage or "Unknown error")
    end
    return versionInfo
end

-- ==========================================================
function pwFunctions.refreshServerPluginStatus(propertyTable, forceRefresh)
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    if not effectivePT.Connected then
        propertyTable.ServerPluginAvailable = false
        propertyTable.ServerPluginStatus = "Server plugin: unavailable (not connected)"
        effectivePT.ServerPluginAvailable = false
        effectivePT.ServerPluginStatus = "Server plugin: unavailable (not connected)"
        if originalPT ~= effectivePT then
            originalPT.ServerPluginAvailable = false
            originalPT.ServerPluginStatus = "Server plugin: unavailable (not connected)"
        end
        return false
    end

    local available, pluginVersion = pwFunctions.hasPiwigoPublishServerPlugin(propertyTable, forceRefresh)
    local ServerPluginStatus = ""
    if available then
        if pluginVersion == "" then
            pluginVersion = {
                major = "0",
                minor = "0",
                revision = "0"
            }
        end
        if tonumber(pluginVersion.major) >= tonumber(minServerPluginVersion.major) then
            if tonumber(pluginVersion.minor) >= tonumber(minServerPluginVersion.minor) then
                ServerPluginStatus = "Server plugin: piwigoPublish-lrc-plugin version " ..
                    pluginVersion.major .. "." .. pluginVersion.minor .. "." .. pluginVersion.revision .. " detected"
            else
                ServerPluginStatus = "Server plugin: version mismatch (server: " ..
                    pluginVersion.major .. "." .. pluginVersion.minor .. "." .. pluginVersion.revision .. ", expected: " .. minServerPluginVersionString .. ")"
            end
        else
            ServerPluginStatus = "Server plugin: version mismatch (installed: " ..
                pluginVersion.major .. "." .. pluginVersion.minor .. "." .. pluginVersion.revision .. ", expected: " .. minServerPluginVersionString .. ")"
        end
    else
        ServerPluginStatus = "Server plugin: not detected"
    end
    propertyTable.ServerPluginAvailable = available
    propertyTable.ServerPluginStatus = ServerPluginStatus
    effectivePT.ServerPluginAvailable = available
    effectivePT.ServerPluginStatus = ServerPluginStatus
    if originalPT ~= effectivePT then
        originalPT.ServerPluginAvailable = effectivePT.ServerPluginAvailable
        originalPT.ServerPluginStatus = effectivePT.ServerPluginStatus
    end

    return available, pluginVersion
end

-- ==========================================================
function pwFunctions.hasPiwigoPublishServerPlugin(propertyTable, forceRefresh)
    -- Detect whether the server-side companion plugin is installed/active.
    log:info("pwFunctions.hasPiwigoPublishServerPlugin")
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)

    if not forceRefresh then
        if effectivePT.piwigoPublishServerPluginAvailable ~= nil then
            return effectivePT.piwigoPublishServerPluginAvailable, ""
        end
        if originalPT ~= effectivePT and originalPT.piwigoPublishServerPluginAvailable ~= nil then
            return originalPT.piwigoPublishServerPluginAvailable, ""
        end
    end

    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    local params = {}

    local fullResponse = pwAPI.plugins_getList(host, apikey, params)
    if fullResponse.status == "error" then
        log:info("pwFunctions.hasPiwigoPublishServerPlugin - error response from server: " .. tostring(fullResponse.errorMessage))
        return false, ""
    else

    end
    local plugins = fullResponse.response.result or {}

    effectivePT.piwigoPublishServerPluginAvailable = false
    local pluginVersion = {
        major = "",
        minor = "",
        revision = ""
    }
    for _, plugin in ipairs(plugins) do
        if type(plugin) == "table" then
            local pluginId = tostring(plugin.id or "")
            local pluginName = tostring(plugin.name or "")
            local idLower = pluginId:lower()
            local nameLower = pluginName:lower()
            if idLower == "piwigopublish-lrc-plugin" then
                local state = plugin.state and tostring(plugin.state):lower() or "unknown"
                local available = (state == "active" or state == "")
                local version = tostring(plugin.version or "")
                local major, minor, revision = version:match("^(%d+)%.(%d+)%.(%d+)")
                pluginVersion.major = major or ""
                pluginVersion.minor = minor or ""
                pluginVersion.revision = revision or ""
                effectivePT.piwigoPublishServerPluginAvailable = available
                effectivePT.piwigoPublishServerPluginVersion = pluginVersion
                log:info("pwFunctions.hasPiwigoPublishServerPlugin - detected id=" ..
                    pluginId .. ", name=" .. pluginName .. ", state=" .. state .. ", version=" .. utils.serialiseVar(pluginVersion))
                break
            end
        end
    end
    if originalPT ~= effectivePT then
        originalPT.piwigoPublishServerPluginAvailable = effectivePT.piwigoPublishServerPluginAvailable
        originalPT.piwigoPublishServerPluginVersion = effectivePT.piwigoPublishServerPluginVersion
    end
    return effectivePT.piwigoPublishServerPluginAvailable, pluginVersion
end

-- ==========================================================
function pwFunctions.getInfos(propertyTable)
    -- return output from pwg.getInfos
    log:info("pwFunctions.getInfos")
    local rtnStatus = {}
    rtnStatus.status = false

    local params = {}

    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey

    local fullresponse = pwAPI.getInfos(host, apikey, params)
    if fullresponse.status == "ok" then
        rtnStatus.status = true
        local apiResult = fullresponse.response.result
        -- pwg.getInfos returns a PwgNamedArray: {infos: [{name, value}, ...]}
        -- Try both structures
        if type(apiResult) == "table" then
            if apiResult.infos then
                rtnStatus.result = apiResult.infos
            elseif #apiResult > 0 then
                rtnStatus.result = apiResult
            else
                rtnStatus.result = apiResult
            end
        end
    elseif fullresponse.status == "error" then
        LrDialogs.message("Cannot get host information from Piwigo - " .. (fullresponse.errorMessage or "Unknown error"))
    else
        LrDialogs.message("Cannot get host information from Piwigo - Unknown response status")
    end
    return rtnStatus
end

-- ==========================================================
function pwFunctions.getServerVideoSupport(propertyTable)
    -- Check server capabilities for video support
    -- Returns { status, piwigoVersion, videoJsInstalled, videoJsActive, serverInfos }
    log:info("pwFunctions.getServerVideoSupport")
    local effectivePT, originalPT = utils.getEffectivePropertyTable(propertyTable)
    local host = effectivePT.host
    local apikey = effectivePT.PWP_apiKey
    local result = {
        status = false,
        piwigoVersion = effectivePT.pwVersion or "unknown",
        videoJsInstalled = false,
        videoJsActive = false,
        serverInfos = {},
    }
    if not (effectivePT.Connected) then
        local rv = pwFunctions.checkConnection(effectivePT)
        if not rv then
            result.errorMessage = "pwFunctions.getServerVideoSupport - cannot connect to piwigo"
            return result
        end
    end



    -- 1. Get server infos (photo/album counts etc.)
    local infosResult = pwFunctions.getInfos(effectivePT)
    if infosResult.status and infosResult.result then
        -- pwg.getInfos returns a named array of {name, value} items
        for _, item in ipairs(infosResult.result) do
            if item.name and item.value then
                result.serverInfos[item.name] = item.value
            end
        end
    end


    local params = {}

    local response = pwAPI.plugins_getList(host, apikey, params)
    if response.status == "error" then
        log:info("pwFunctions.hasPiwigoPublishServerPlugin - error response from server: " .. tostring(response.errorMessage))
        return false
    else

    end
    local plugins = response.result or {}


    if plugins then
        for _, plugin in ipairs(plugins) do
            if type(plugin) == "table" then
                local pluginId = tostring(plugin.id or "")
                local pluginName = tostring(plugin.name or "")
                -- Match on id or name, covering "piwigo-videojs", "videojs", "VideoJS", etc.
                local idLower = pluginId:lower()
                local nameLower = pluginName:lower()
                if idLower:find("videojs") or idLower:find("video_js")
                    or nameLower:find("videojs") or nameLower:find("video_js") then
                    result.videoJsInstalled = true
                    local state = plugin.state and tostring(plugin.state) or "unknown"
                    result.videoJsActive = (state == "active")
                    result.videoJsName = plugin.name or pluginId
                    log:info("pwFunctions.getServerVideoSupport - VideoJS plugin found: id=" ..
                        pluginId .. " name=" .. pluginName .. " state=" .. state)
                    break
                end
            end
        end
        if not result.videoJsInstalled then
            log:info("pwFunctions.getServerVideoSupport - scanned " .. #plugins ..
                " plugins, VideoJS not found")
        end
    else
        log:info("pwFunctions.getServerVideoSupport - unexpected plugin list structure")
    end


    -- 3. Get detailed server config via pwg.companion.getConfig (PiwigoPublish Companion plugin)
    result.serverConfig = nil
    result.companionAvailable = false

    local fullResponse = pwAPI.companion_video_getConfig(host, apikey, params)
    if fullResponse.status == "ok" then
        result.serverConfig = fullResponse.response.result
        result.companionAvailable = true
        log:info("pwFunctions.getServerVideoSupport - companion plugin detected, config retrieved")
    end

    result.status = true
    return result
end

-- ==========================================================
-- S E R V I C E   S E T U P   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.importAlbums(propertyTable)
    -- Import albums from piwigo and build local album structure based on piwigo categories
    -- will use remoteId in collections and collection sets to track piwigo category ids
    -- if collections or collections sets already exist they are maintained

    log:info("pwFunctions:importAlbums")
    -- getPublishService to get reference to this publish service - returned in propertyTable._service
    local rv, publishService = pwFunctions.getPublishService(propertyTable)
    if not rv then
        utils.handleError('pwFunctions:importAlbums - cannot find publish service - has it been saved?',
            "Error: Cannot find Piwigo publish service - has it been saved?")
        return
    end
    publishService = propertyTable._service
    if not publishService then
        utils.handleError('pwFunctions:importAlbums - publish service is nil', "Error: Piwigo publish service is nil.")
        return
    end
    -- check connection to piwigo
    if not propertyTable.Connected then
        rv = pwFunctions.checkConnection(propertyTable)
        if not rv then
            utils.handleError('pwFunctions:importAlbums - cannot connect to piwigo',
                "Error: Cannot connect to Piwigo server.")
            return
        end
    end
    -- get categories from piwigo
    local allCats

    rv, allCats = pwFunctions.pwCategoriesGet(propertyTable, "")
    if not rv then
        utils.handleError('pwFunctions:importAlbums - cannot get categories from piwigo',
            "Error: Cannot get categories from Piwigo server.")
        return
    end
    if utils.nilOrEmpty(allCats) then
        utils.handleError('pwFunctions:importAlbums - no categories found in piwigo',
            "Error: No categories found in Piwigo server.")
        return
    end

    -- hierarchical table of categories
    local catHierarchy = buildCatHierarchy(allCats)
    local statusData = {
        existing = 0,
        collectionSets = 0,
        collections = 0,
        errors = 0,
        maxDepth = 0,
        numAlbums = 0,
        numAlbumsProcessed = 0,
    }
    statusData.numAlbums = #allCats
    if statusData.numAlbums == 0 then
        LrDialogs.message("Import Piwigo Albums", "No albums found to import.")
        return
    end
    local numAlbumsProcessed = 0
    local result = LrDialogs.confirm("Import Piwigo Albums",
        "This will process " .. statusData.numAlbums .. " albums from Piwigo", "Ok", "Cancel")
    if result ~= 'ok' then
        return false
    end
    LrFunctionContext.callWithContext("importAlbumStructure", function(context)
        local progressScope = LrDialogs.showModalProgressDialog({
            title = "Import albums - " .. statusData.numAlbums .. " to process",
            caption = "Starting...",
            width = 300,
            cannotCancel = false,
            functionContext = context,
        })


        for cc, thisNode in pairs(catHierarchy) do
            -- each thisNode is a top level Piwigo album
            if progressScope:isCanceled() then
                break
            end
            progressScope:setCaption("Processed " .. statusData.numAlbumsProcessed .. " of " .. statusData.numAlbums)
            progressScope:setPortionComplete(statusData.numAlbumsProcessed, statusData.numAlbums)

            local parentNode = "" -- set to empty string to start at publishservice collection root
            -- now create publishcollectionsets and publishcollections for this album and it's sub albums
            createCollectionsFromCatHierarchy(thisNode, parentNode, propertyTable, statusData, progressScope, 0)
        end
        progressScope:setCaption("Done")
        progressScope:setPortionComplete(1, 1)
        progressScope:done()
    end)
    LrDialogs.message("Import Piwigo Albums",
        string.format("%s new collections, %s new collection sets, %s existing, %s errors", statusData.collections, statusData.collectionSets, statusData.existing, statusData
            .errors))
end

-- ==========================================================
function pwFunctions.validatePiwigoStructure(propertyTable, options)
    -- function to check remote Piwigo structure is consistent with local collection / set structure
    -- does each collection / set have a corresponding Piwigo album
    -- are collection / set remooteIds correct

    -- will create Piwigo albums if missing
    -- will add remoteIds to local collection / sets if missing
    -- will not create any new collection / sets

    -- By default a collection / set linked to an album that exists on Piwigo is left alone, and
    -- the changes are shown for confirmation first.
    -- options.relinkByPath = true matches by name path only and relinks without asking: used
    -- after cloning a service to another host, where the old remote ids belong to the other server.
    options = options or {}
    local relinkByPath = options.relinkByPath and true or false

    local allCats
    local catalog = LrApplication.activeCatalog()
    local rv, publishService = pwFunctions.getPublishService(propertyTable)
    --if not pwFunctions.getPublishService(propertyTable) then
    if not rv then
        utils.handleError("pwFunctions.validatePiwigoStructure - Cannot find Piwigo publish service for host/user.",
            "Error in validatePiwigoStructure: Cannot find Piwigo publish service for host/user.")
        return false
    end
    publishService = propertyTable._service
    if not publishService then
        utils.handleError("pwFunctions.validatePiwigoStructure - Piwigo publish service is nil.", "Error in validatePiwigoStructure: Piwigo publish service is nil.")
        return false
    end

    rv = pwFunctions.checkConnection(propertyTable)
    if not rv then
        utils.handleError("pwFunctions.validatePiwigoStructure - Cannot connect to Piwigo server", "Error in validatePiwigoStructure: Cannot connect to Piwigo server.")
        return false
    end

    -- get all categories from Piwigo

    rv, allCats = pwFunctions.pwCategoriesGet(propertyTable, "")
    if not rv then
        utils.handleError("pwFunctions.validatePiwigoStructure - Cannot get categories from Piwigo server.",
            "Error in validatePiwigoStructure: Cannot get categories from Piwigo server.")
        return
    end
    --if utils.nilOrEmpty(allCats) then
    --    utils.handleError('pwFunctions:validatePiwigoStructure - no categories found in piwigo',
    --        "Error: No categories found in Piwigo server.")
    --    return
    --end
    -- hierarchical table of categories
    local catHierarchy = {}

    if allCats then
        catHierarchy = buildCatHierarchy(allCats)
    end

    -- build normalised views of Piwigo Albums and local collection / sets
    local pwIndexByPath, pwIndexById = normalisePiwigoAlbums(catHierarchy)


    local lrIndexByPath, lrIndexById
    catalog:withReadAccessDo(function()
        lrIndexByPath, lrIndexById = normalisePublishService(publishService)
    end)

    -- compare tables of album paths and ceate table of issues e.g.
    local issues = validatePublishAgainstPiwigo(lrIndexByPath, pwIndexByPath, pwIndexById, relinkByPath)
    for _, d in ipairs(issues.differs) do
        log:info(string.format("validatePiwigoStructure - %s %s is linked to Piwigo album %s at %s: left unchanged",
            d.kind, d.path, tostring(d.remoteId), d.piwigoPath))
    end
    for _, a in ipairs(issues.alreadyLinked) do
        log:info(string.format(
            "validatePiwigoStructure - %s %s not linked: Piwigo album %s at that path is linked to another collection",
            a.kind, a.path, tostring(a.piwigoId)))
    end
    if not relinkByPath then
        if not vps_confirmChanges(catalog, issues) then
            return false
        end
    end

    -- now process any issues
    local numCreated, numFailed = vps_createMissingPiwigoAlbumsFromIssues(catalog, propertyTable, publishService,
        lrIndexByPath, lrIndexById, pwIndexByPath, issues)
    local numFixed = vps_fixRemoteIdMismatchesAndUpdateDets(catalog, propertyTable, publishService, lrIndexByPath,
        lrIndexById, pwIndexByPath, issues)
    local numSpecial = vps_fixSpecialCollections(catalog, propertyTable, publishService, lrIndexByPath, lrIndexById,
        pwIndexByPath, issues)
    LrDialogs.message("Check Piwigo Structure", string.format(
        "Albums created on Piwigo: %s, Piwigo links updated: %s, Albums unable to create: %s, Collections left unchanged: %s (check log file for details)",
        numCreated, numFixed, numFailed, #issues.differs + #issues.alreadyLinked))
end

-- ==========================================================
function pwFunctions.fixSpecialCollectionNames(catalog, publishService, propertyTable)
    -- fix extra space in specialCollectionNames
    -- get all collectionsets
    local collSets = {}
    collSets = pwFunctions.recursePubCollectionSets(publishService, collSets)

    -- Now look for specialCollections for each collset
    for cs, collSet in pairs(collSets) do
        local childColls = collSet:getChildren()
        if childColls then
            local parentName = collSet:getName()
            for cc, childCol in pairs(childColls) do
                local ccName = childCol:getName()
                local remoteId = childCol:getRemoteId()
                if string.sub(ccName, 1, 10) == "[Photos in" and string.sub(ccName, -2) == " ]" then
                    -- special collection - fix name by removing space prior to ]

                    local newName = pwFunctions.buildSpecialCollectionName(parentName)
                    log:info("pwFunctions.fixSpecialCollectionNames - " .. ccName .. " fixed to " .. newName)
                    catalog:withWriteAccessDo("Set Collection Name", function()
                        childCol:setName(newName)
                    end)
                end
            end
        end
    end
end

-- ==========================================================
-- E X T R A   O P T I O N    M E N U   F U N C T I O N S
-- ==========================================================

-- ==========================================================
function pwFunctions.setAlbumCover(publishService)
    -- Set album cover on Piwigo Album

    log:info("pwFunctions.setAlbumCover")
    log:info("publishservice" .. publishService:getName())
    local catalog = LrApplication.activeCatalog()
    local publishSettings = publishService:getPublishSettings()
    log:info("publishSettings\n" .. utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))

    if not publishSettings then
        LrDialogs.message("pwFunctions.setAlbumCover - Can't find PublishSettings for this publish collection", "",
            "warning")
        return false
    end
    local selPhotos = catalog:getTargetPhotos()
    local sources = catalog:getActiveSources()
    if utils.nilOrEmpty(selPhotos) then
        LrDialogs.message("Please select a photo to set as album cover", "", "warning")
        return false
    end
    if #selPhotos > 1 then
        LrDialogs.message(
            "Please select a single photo to set as album cover (" .. #selPhotos .. " currently selected)", "",
            "warning")
        return false
    end

    -- we now have a single photo.
    local selPhoto = selPhotos[1]
    --log:info("Selected photo is " .. selPhoto.localIdentifier)

    -- is source a LrPublishedCollection or LrPublishedCollectionSet in selected published service
    local useService = nil
    local useSource = nil
    local catId = nil
    for s, source in pairs(sources) do
        if source:type() == "LrPublishedCollection" or source:type() == "LrPublishedCollectionSet" then
            -- log:info("Source " .. s .. " is " .. source:getName())
            local thisService = source:getService()
            if thisService:getName() == publishService:getName() then
                useService = thisService
                useSource = source
                catId = source:getRemoteId()
                break
            end
        end
    end
    if not useService then
        LrDialogs.message("Please select a photo in the selected publish service (" .. publishService:getName() .. ")",
            "", "warning")
        return false
    end
    if not useSource then
        LrDialogs.message("Please select a photo in the selected publish service (" .. publishService:getName() .. ")",
            "", "warning")
        return false
    end
    if not catId then
        LrDialogs.message(
            "pwFunctions.setAlbumCover - Can't find Piwigo album ID for remoteId for this publish collection", "",
            "warning")
        return false
    end
    --log:info("Source is " .. useSource:getName())
    -- is photo in that source
    -- if so then we can set it as reference photo for album on Piwigo
    -- find publised photo in this collection / set
    local thisPubPhoto = pwFunctions.findPhotoInCollectionSet(useSource, selPhoto)
    if not thisPubPhoto then
        LrDialogs.message("pwFunctions.setAlbumCover - Can't find this photo in collection set or collections", "",
            "warning")
        return false
    end
    local remoteId = thisPubPhoto:getRemoteId()
    if not remoteId then
        LrDialogs.message("pwFunctions.setAlbumCover - Can't find Piwigo photo ID for this photo", "", "warning")
        return false
    end
    -- get reference to this photo in useSource to get remoteId

    -- log:info("useService is " .. useService:getName())
    local result = LrDialogs.confirm("Set Piwigo Album Cover",
        "Set select photo as cover photo for " .. useSource:getName() .. "?", "Ok", "Cancel")
    if result ~= 'ok' then
        return false
    end

    log:info("Setting  photo " .. remoteId .. " as cover for " .. catId)
    -- set as the representative photo for an album.
    -- the Piwigo web service doesn't require that the photo belongs to the album but this function does
    -- use pwg.categories.setRepresentative(categoryId, photoId), POST only, Admin only

    local rv

    -- check connection to piwigo
    if not (publishSettings.Connected) then
        rv = pwFunctions.checkConnection(publishSettings)
        if not rv then
            LrDialogs.message("pwFunctions.setAlbumCover - cannot connect to piwigo")
            return false
        end
    end

    -- check role is admin level
    if publishSettings.userStatus ~= "webmaster" then
        LrDialogs.message("pwFunctions.setAlbumCover - User needs webmaster role on piwigo gallery at " .. publishSettings.host ..
            " to set album cover")
        return false
    end
    local host = publishSettings.host
    local apikey = publishSettings.apikey
    -- now update Piwigo
    local params = { {
        name = "category_id",
        value = catId
    }, {
        name = "image_id",
        value = remoteId
    } }

    local fullResponse = pwAPI.categories_setRepresentative(host, apikey, params)
    if fullResponse.status ~= "ok" then
        LrDialogs.message("Unable to set cover photo - " .. (fullResponse.errorMessage or "unknown error"))
        return false
    end


    return true
end

-- ==========================================================
return pwFunctions
