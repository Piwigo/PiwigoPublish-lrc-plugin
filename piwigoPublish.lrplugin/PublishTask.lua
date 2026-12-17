--[[

    PublishTask.lua

    Publish Tasks for Piwigo Publisher plugin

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

PublishTask = {}


-- ==========================================================
-- L O C A L   F U N C T I O N S
-- ==========================================================

-- Functions for UI Management
-- *************************************************
local function valueEqual(a, b)
    -- Define a value_equal function for the popup_menu
    return a == b
end

-- ************************************************
-- ************************************************
-- Shared helpers for viewForCollectionSettings / viewForCollectionSetSettings
-- ************************************************
local function initCollectionSettingsDefaults(collectionSettings)
    local defaults = {
        albumDescription      = "",
        albumPrivate          = false,
        enableCustom          = false,
        reSize                = false,
        reSizeParam           = "Long Edge",
        reSizeNoEnlarge       = true,
        reSizeLongEdge        = 1024,
        reSizeShortEdge       = 1024,
        reSizeW               = 1024,
        reSizeH               = 1024,
        reSizeMP              = 5,
        reSizePC              = 50,
        metaData              = "All",
        metaDataNoPerson      = true,
        metaDataNoLocation    = false,
        mdTitle               = "{{title}}",
        mdDescription         = "{{caption}}",
        KwFullHierarchy       = true,
        KwSynonyms            = true,
        KwFilterInclude       = "",
        KwFilterExclude       = "",
        syncSortOrderOverride = "default",
    }
    for key, defaultVal in pairs(defaults) do
        if collectionSettings[key] == nil then
            collectionSettings[key] = defaultVal
        end
    end
end

-- ************************************************
local function buildCommonCollectionUI(f, bind, share, collectionSettings, publishSettings)
    local pwAlbumUI = UIHelpers.createPiwigoAlbumSettingsUI(f, share, bind, collectionSettings, publishSettings)

    local metaDataUI = UIHelpers.createMetaDataUI(f, bind, collectionSettings, publishSettings)

    local kwFilterUI = UIHelpers.createKeywordFilteringUI(f, bind, collectionSettings, publishSettings)

    local sortOrderUI = UIHelpers.createSortOrderUI(f, bind, collectionSettings, publishSettings)

    return pwAlbumUI, metaDataUI, sortOrderUI, kwFilterUI
end

-- ************************************************
local function addSubtreeIds(collOrSet, ids)
    -- record the local ids of a published collection or set and of everything inside it
    ids[collOrSet.localIdentifier] = true
    if collOrSet:type() == "LrPublishedCollectionSet" then
        for _, child in ipairs(collOrSet:getChildCollections()) do
            addSubtreeIds(child, ids)
        end
        for _, child in ipairs(collOrSet:getChildCollectionSets()) do
            addSubtreeIds(child, ids)
        end
    end
end

-- ************************************************
local function findCollectionsUsingAlbums(albumIds, host, excludeIds)
    -- find the published collections and sets, in every publish service of this plug-in
    -- on the same Piwigo host, whose remote id is a key of albumIds (album ids as strings),
    -- leaving out those whose local id is a key of excludeIds.
    -- Returns a list of { albumId = <string>, usedBy = "<service> → <collection>" }
    local found = {}
    local function check(collOrSet, serviceName)
        local remoteId = collOrSet:getRemoteId()
        if remoteId and albumIds[tostring(remoteId)] and not excludeIds[collOrSet.localIdentifier] then
            table.insert(found, {
                albumId = tostring(remoteId),
                usedBy = serviceName .. " → " .. collOrSet:getName()
            })
        end
    end
    local function visit(container, serviceName)
        for _, coll in ipairs(container:getChildCollections()) do
            check(coll, serviceName)
        end
        for _, set in ipairs(container:getChildCollectionSets()) do
            check(set, serviceName)
            visit(set, serviceName)
        end
    end
    for _, service in ipairs(PiwigoAPI.getPublishServicesForPlugin(_PLUGIN.id)) do
        if (service:getPublishSettings().host or "") == (host or "") then
            visit(service, service:getName())
        end
    end
    return found
end

-- ==========================================================
-- G L O B A L   F U N C T I O N S
-- ==========================================================

-- ************************************************
function PublishTask.canAddCommentsToService(publishSettings)
    log:info("PublishTask.canAddCommentToPublishedPhoto")
    -- check if Piwgo has comments enabled
    --local commentsEnabled = pwFunctions.pwCheckComments(publishSettings)
    local commentsEnabled = true
    return commentsEnabled
end

-- ************************************************
function PublishTask.didCreateNewPublishService(publishSettings, info)
    log:info("PublishTask.didCreateNewPublishService")
    -- remove default collection if present
    local catalog = LrApplication.activeCatalog()
    local publishService = info.publishService
    local childCollections = publishService:getChildCollections() or {}
    for i, childColl in pairs(childCollections) do
        if childColl:getName() == "default" then
            catalog:withWriteAccessDo("Delete default collection", function()
                childColl:delete()
            end)
        end
    end
end

-- ************************************************
function PublishTask.didUpdatePublishService(publishSettings, info)
    log:info("PublishTask.didUpdatePublishService")
end

-- ************************************************
function PublishTask.shouldDeletePublishService(publishSettings, info)
    -- TODO
    -- Add dialog with details of photos and sub collections that will be orphaned if delete goes ahead
    log:info("PublishTask.shouldDeletePublishService")
end

-- ************************************************
function PublishTask.willDeletePublishService(publishSettings, info)
    -- TODO
    -- Add dialog with details of photos and sub collections that will be orphaned if delete goes ahead
    log:info("PublishTask.willDeletePublishService")
end

-- ************************************************
function PublishTask.shouldDeletePublishedCollection(publishSettings, info)
    -- TODO
    -- Add dialog with details of photos and sub collections that will be orphaned if delete goes ahead
    log:info("PublishTask.shouldDeletePublishedCollection")
end

-- ************************************************
function PublishTask.shouldDeletePhotosFromServiceOnDeleteFromCatalog(publishSettings, nPhotos)
    return nil -- Show builtin Lightroom dialog.
end

-- ************************************************
function PublishTask.imposeSortOrderOnPublishedCollection(publishSettings, info, remoteIdSequence)
    -- Keep this callback intentionally minimal and rely only on fields that are
    -- consistently present in Lightroom's callback payload.
    log:info("PublishTask.imposeSortOrderOnPublishedCollection")

    local finalSequence = remoteIdSequence or {}

    local shouldSync = false
    local collectionSettings = (info and info.collectionSettings) or {}
    local override = collectionSettings.syncSortOrderOverride or "default"
    log:info("PublishTask.imposeSortOrderOnPublishedCollection - syncSortOrderOverride: " .. override)
    if override == "always" then
        shouldSync = true
    elseif override == "never" then
        shouldSync = false
    else
        shouldSync = publishSettings.syncPhotoSortOrder or false
    end

    if shouldSync and #finalSequence > 0 then
        local categoryId = (info and (info.remoteCollectionId or info.remoteId)) or nil
        if categoryId then
            log:info("PublishTask.imposeSortOrderOnPublishedCollection - syncing sort order for category " ..
                tostring(categoryId) .. ", " .. #finalSequence .. " photos")
            -- If the companion server plugin is available, force album sorting to use rank first.
            if pwFunctions.hasPiwigoPublishServerPlugin(publishSettings, false) then
                local orderStatus = pwFunctions.pwCategoriesSetSortOrder(publishSettings, categoryId, "rank ASC")
                if not orderStatus.status then
                    log:info("PublishTask.imposeSortOrderOnPublishedCollection - unable to set image_order: " ..
                        (orderStatus.statusMsg or "unknown error"))
                end
            end

            local callStatus = pwFunctions.pwImagesSetRank(publishSettings, categoryId, finalSequence)
            if not callStatus.status then
                log:info("PublishTask.imposeSortOrderOnPublishedCollection - setRank failed: " ..
                    (callStatus.statusMsg or "unknown error"))
            end
        else
            log:info("PublishTask.imposeSortOrderOnPublishedCollection - no remoteId for collection, skipping sort sync")
        end
    end

    -- Return Lightroom's computed order unchanged.
    return finalSequence
end

-- ************************************************
function PublishTask.validatePublishedCollectionName(name)
    -- look for [ and ]
    if string.sub(name, 1, 1) == "[" or string.sub(name, -1) == "]" then
        return false, "Cannot use [ ] at start and end of album name - clashes with special collections"
    end

    return true
end

-- ************************************************
function PublishTask.getCollectionBehaviorInfo(publishSettings)
    return {
        defaultCollectionName = 'default',
        defaultCollectionCanBeDeleted = true,
        canAddCollection = true,
        -- Allow unlimited depth of collection sets
        -- maxCollectionSetDepth = 0,
    }
end

-- ************************************************
function PublishTask.viewForCollectionSettings(f, publishSettings, info)
    log:info("PublishTask.viewForCollectionSettings")

    local thisName = info.name or ""
    if string.sub(thisName, 1, 1) == "[" and string.sub(thisName, -1) == "]" then
        LrDialogs.message(
            "Edit Piwigo Album",
            "Cannot edit special collection " .. thisName .. " created by Piwigo Publisher plugin",
            "info"
        )
        return false
    end

    local bind = LrView.bind
    local share = LrView.share
    local collectionSettings = assert(info.collectionSettings)

    initCollectionSettingsDefaults(collectionSettings)
    local pwAlbumUI, metaDataUI, sortOrderUI, kwFilterUI = buildCommonCollectionUI(f, bind, share, collectionSettings,
        publishSettings)

    local allowCustomAlbumSettings = publishSettings and publishSettings.PWP_customAlbumSettings == true
    local UI
    if allowCustomAlbumSettings then
        local customSettingsUI = UIHelpers.createExportSettingsGroupBox(f, bind, collectionSettings, publishSettings)
        UI = f:column {
            spacing = f:control_spacing(),
            pwAlbumUI,
            metaDataUI,
            sortOrderUI,
            kwFilterUI,
            customSettingsUI,
        }
    else
        UI = f:column {
            spacing = f:control_spacing(),
            pwAlbumUI,
        }
    end
    return UI
end

-- ************************************************
function PublishTask.updateCollectionSettings(publishSettings, info)
    -- this callback is triggered by LrC when a change is made to an existing collection or a new one is created

    -- We use it for the creation of new collections to create a corresponding album on Piwigo
    -- and to update album description on existing albums if set

    local metaData = {}
    local CollectionName = info.name
    local Collection = info.publishedCollection
    local publishService = info.publishService


    if not publishService then
        log:info('updateCollectionSettings - publishSettings:\n' ..
            utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))
        utils.handleError('updateCollectionSettings - cannot connect find publishService')
        return nil
    end
    -- serviceState is a global table containing publishService specific statusData
    local serviceState = PWStatusManager.getServiceState(publishService)
    local serviceId = publishService.localIdentifier
    log:info("PublishTask.updateCollectionSettings")
    if serviceState.PiwigoBusy then
        -- pwigo processing another request - throw error
        error("Piwigo Publisher is busy. Please try later.")
    end

    local callStatus = {
        status = false,
        statusMsg = ""
    }

    local collectionSettings = assert(info.collectionSettings)
    -- piwigo album settings
    if collectionSettings.albumDescription == nil then
        collectionSettings.albumDescription = ""
    end
    if collectionSettings.albumPrivate == nil then
        collectionSettings.albumPrivate = false
    end

    local remoteId = Collection:getRemoteId()

    metaData.name = CollectionName
    metaData.type = "collection"
    metaData.remoteId = remoteId
    metaData.description = collectionSettings.albumDescription or ""
    if collectionSettings.albumPrivate then
        metaData.status = "private"
    else
        metaData.status = "public"
    end
    -- enable all updates for this album
    metaData.renameOnly = false
    if not (utils.nilOrEmpty(remoteId)) then
        -- collection has a remoteId so get album from piwigo
        local thisCat = pwFunctions.pwCategoriesGetThis(publishSettings, remoteId)
        if not thisCat then
            utils.handleError('Publish photos to Piwigo - cannot check category exists on piwigo at ' ..
                publishSettings.host)
            return nil
        end
        local rtnStatus = pwFunctions.pwCategoriesSetinfo(publishSettings, info, metaData)
        return rtnStatus
    end

    -- create new album on Piwigo

    if utils.nilOrEmpty(info.parents) then
        -- creating album at root of publish service
        metaData.parentCat = ""
    else
        metaData.parentCat = info.parents[#info.parents].remoteCollectionId or ""
    end

    callStatus = pwFunctions.pwCategoriesAdd(publishSettings, info, metaData, callStatus)
    if callStatus and callStatus.status then
        -- add remote id and url to collection
        local catalog = LrApplication.activeCatalog()

        -- switch to use pwFunctions.createPublishCollection
        catalog:withWriteAccessDo("Add Piwigo details to collections", function()
            Collection:setRemoteId(callStatus.newCatId)
            Collection:setRemoteUrl(publishSettings.host .. "/index.php?/category/" .. callStatus.newCatId)
        end)
        LrDialogs.message(
            "New Piwigo Album",
            "New Piwigo Album " .. metaData.name .. " created with Piwigo Cat Id " .. callStatus.newCatId,
            "info"
        )
    end

    return callStatus
end

-- ************************************************
function PublishTask.viewForCollectionSetSettings(f, publishSettings, info)
    local bind = LrView.bind
    local share = LrView.share
    local collectionSettings = assert(info.collectionSettings)


    initCollectionSettingsDefaults(collectionSettings)

    local pwAlbumUI, metaDataUI, sortOrderUI, kwFilterUI = buildCommonCollectionUI(f, bind, share, collectionSettings,
        publishSettings)

    local allowCustomAlbumSettings = publishSettings and publishSettings.PWP_customAlbumSettings == true
    local UI
    if allowCustomAlbumSettings then
        local customSettingsUI = UIHelpers.createExportSettingsGroupBox(f, bind, collectionSettings, publishSettings)
        UI = f:column {
            spacing = f:control_spacing(),
            pwAlbumUI,
            metaDataUI,
            sortOrderUI,
            kwFilterUI,
            customSettingsUI,
        }
    else
        UI = f:column {
            spacing = f:control_spacing(),
            pwAlbumUI,
        }
    end

    return UI
end

-- ************************************************
function PublishTask.updateCollectionSetSettings(publishSettings, info)
    -- this callback is triggered by LrC when a change is made to an existing collectionset and when a new one is created
    -- We use it only for the creation of new collections to create a corresponding album on Piwigo
    -- therefore we need to check if the associated piwigo album already exists and do nothing if so
    log:info("PublishTask.updateCollectionSetSettings")
    local CollectionName = info.name
    local Collection = info.publishedCollection
    local publishService = info.publishService

    if not publishService then
        log:info('updateCollectionSettings - publishSettings:\n' ..
            utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))
        utils.handleError('updateCollectionSettings - cannot connect find publishService')
        return nil
    end
    -- serviceState is a global table containing publishService specific statusData
    local serviceState = PWStatusManager.getServiceState(publishService)
    local serviceId = publishService.localIdentifier
    if serviceState.PiwigoBusy then
        -- pwigo processing another request - throw error
        error("Piwigo Publisher is busy. Please try later.")
    end
    local callStatus = {
        status = false,
        statusMsg = ""
    }



    local collectionSettings = assert(info.collectionSettings)
    local remoteId = Collection:getRemoteId()
    local name = info.name


    -- piwigo album settings
    if collectionSettings.albumDescription == nil then
        collectionSettings.albumDescription = ""
    end
    if collectionSettings.albumPrivate == nil then
        collectionSettings.albumPrivate = false
    end
    -- check if remoteId is present on this collection
    local metaData = {}
    metaData.name = name
    metaData.remoteId = remoteId

    metaData.description = collectionSettings.albumDescription or ""
    if collectionSettings.albumPrivate then
        metaData.status = "private"
    else
        metaData.status = "public"
    end


    -- update albumdesc if album exists and set
    metaData.name = CollectionName
    metaData.type = "collectionset"
    metaData.description = collectionSettings.albumDescription
    -- enable all updates for this album
    metaData.renameOnly = false

    --log:info("PublishTask.updateCollectionSetSettings - info\n" .. utils.serialiseVar(info))
    --log:info("PublishTask.updateCollectionSetSettings - metaData\n" .. utils.serialiseVar(metaData))
    if not (utils.nilOrEmpty(remoteId)) then
        -- collection has a remoteId so get album from piwigo
        local thisCat = pwFunctions.pwCategoriesGetThis(publishSettings, remoteId)
        if not thisCat then
            utils.handleError('Publish photos to Piwigo - cannot check category exists on piwigo at ' ..
                publishSettings.host)
            return nil
        end
        local rtnStatus = pwFunctions.pwCategoriesSetinfo(publishSettings, info, metaData)
        return rtnStatus
    end

    -- create new album on Piwigo

    if utils.nilOrEmpty(info.parents) then
        -- creating album at root of publish service
        metaData.parentCat = ""
    else
        metaData.parentCat = info.parents[#info.parents].remoteCollectionId or ""
    end

    callStatus = pwFunctions.pwCategoriesAdd(publishSettings, info, metaData, callStatus)
    if callStatus.status then
        -- add remote id and url to collection
        -- switch to use pwFunctions.createPublishCollectionSet
        local catalog = LrApplication.activeCatalog()
        --[[
        local ok, err = utils.withWriteAccess(catalog, "Add Piwigo details to collections", function()
            Collection:setRemoteId(callStatus.newCatId)
            Collection:setRemoteUrl(publishSettings.host .. "/index.php?/category/" .. callStatus.newCatId)
        end, { timeout = 5 })

        if not ok then
            utils.handleError("Failed to add Piwigo details to collection - could not obtain catalog write access: " .. tostring(err))
        end
        ]]

        catalog:withWriteAccessDo("Add Piwigo details to collections", function()
            Collection:setRemoteId(callStatus.newCatId)
            Collection:setRemoteUrl(publishSettings.host .. "/index.php?/category/" .. callStatus.newCatId)
        end)

        LrDialogs.message(
            "New Piwigo Album",
            "New Piwigo Album " .. metaData.name .. " created with id " .. callStatus.newCatId,
            "info"
        )
    end

    return callStatus
end

-- ************************************************
function PublishTask.reparentPublishedCollection(publishSettings, info)
    -- ablums being rearranged in publish service
    -- neee to reflect this in piwigo
    log:info("PublishTask.reparentPublishedCollection")

    local publishService = info.publishService
    if not publishService then
        log:info('reparentPublishedCollection - publishSettings:\n' ..
            utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))
        utils.handleError('reparentPublishedCollection - cannot connect find publishService')
        return false
    end
    -- serviceState is a global table containing publishService specific statusData
    local serviceState = PWStatusManager.getServiceState(publishService)
    local serviceId = publishService.localIdentifier
    if not PWStatusManager.tryAcquireBusy(publishService) then
        -- pwigo processing another request - throw error
        LrErrors.throwUserError("Piwigo Publisher is busy. Please try later.")
        return false
    end

    -- check for special collection and prevent change if so
    local publishCollection = info.publishedCollection

    -- check for special collections and do not delete Piwigo album if so
    -- can't check remote id against parent remote id as parent will be new parent not current
    -- so just check name format
    -- Lightroom calls this function inside a task and reverts the move in the catalog
    -- when it throws an error, so every refusal below releases the busy flag first and
    -- then throws.
    local thisName = info.name
    if string.sub(thisName, 1, 1) == "[" and string.sub(thisName, -1) == "]" then
        PWStatusManager.setPiwigoBusy(publishService, false)
        LrErrors.throwUserError("Cannot re-parent a special collection")
    end

    local callStatus = {}
    local allParents = info.parents
    local myCat = info.remoteId
    local parentCat
    -- which collection is being moved and to where
    if utils.nilOrEmpty(allParents) then
        parentCat = 0 -- move to root
    else
        parentCat = allParents[#allParents].remoteCollectionId
        if utils.nilOrEmpty(parentCat) then
            PWStatusManager.setPiwigoBusy(publishService, false)
            LrErrors.throwUserError("Error moving album: the destination collection set " .. tostring(allParents[#allParents].name) .. " has no Piwigo album.")
        end
    end
    --[[
    LrTasks.startAsyncTask(function()
        callStatus = pwFunctions.pwCategoriesMove(publishSettings, info, myCat, parentCat, callStatus)
        if not (callStatus.status) then
            LrErrors.throwUserError("Error moving album: " .. callStatus.statusMsg)
            PWStatusManager.setPiwigoBusy(publishService, false)
            return false
        end
        PWStatusManager.setPiwigoBusy(publishService, false)
        return true
    end)
    ]]
    local ok, callStatus = LrTasks.pcall(pwFunctions.pwCategoriesMove, publishSettings, info, myCat, parentCat, {})
    PWStatusManager.setPiwigoBusy(publishService, false)
    if not ok then
        LrErrors.throwUserError("Error moving album: " .. tostring(callStatus))
    end
    if not callStatus.status then
        LrErrors.throwUserError("Error moving album: " .. (callStatus.statusMsg or "unknown error"))
    end
end

-- ************************************************
function PublishTask.renamePublishedCollection(publishSettings, info)
    log:info("PublishTask.renamePublishedCollection")
    local callStatus = {}
    callStatus.status = false
    -- called for both collections and collectionsets
    local publishService = info.publishService
    if not publishService then
        log:info('renamePublishedCollection - publishSettings:\n' ..
            utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))
        utils.handleError('renamePublishedCollection - cannot connect find publishService')
        return nil
    end
    -- serviceState is a global table containing publishService specific statusData
    local serviceState = PWStatusManager.getServiceState(publishService)
    local remoteId = info.remoteId
    local newName = info.name
    local collection = info.publishedCollection
    local oldName = collection:getName()
    local collectionSettings = nil
    if collection:type() == "LrPublishedCollectionSet" then
        collectionSettings = collection:getCollectionSetInfoSummary()
    else
        collectionSettings = collection:getCollectionInfoSummary()
    end
    local metaData = {}
    metaData.name = newName
    metaData.remoteId = remoteId
    metaData.oldName = oldName
    metaData.description = collectionSettings.albumDescription or ""
    if collectionSettings.albumPrivate then
        metaData.status = "private"
    else
        metaData.status = "public"
    end

    -- indicate that only the name of the album is being changed, not other metadata
    metaData.renameOnly = true

    local serviceId = publishService.localIdentifier
    if string.sub(oldName, 1, 1) == "[" and string.sub(oldName, -1) == "]" then
        callStatus.statusMsg = "Cannot re-name a special collection"
    else
        if utils.nilOrEmpty(remoteId) then
            callStatus.statusMsg = "no album found on Piwigo"
        else
            if serviceState.PiwigoBusy then
                callStatus.statusMsg = "Piwigo Publisher is busy. Please try later."
            else
                callStatus = pwFunctions.pwCategoriesSetinfo(publishSettings, info, metaData)
            end
        end
    end
    if callStatus and callStatus.status then
        -- if this is Publishedcollection then need to update metadata in photos in this collection
        -- address metadata changes if any
        -- go through all published photos in this collection and update metadata
        -- need to check that remoteUrl is same as metadata field as photo may be in multiple publish collections
        -- check all published photos in this collection
        log:info("PublishTask.renamePublishedCollection - updating photo metadata in renamed collection - collection is a " .. collection:type())
        if collection:type() == "LrPublishedCollection" then
            -- only PublishedCollections have photos
            pwFunctions.updateMetaDataforCollection(publishSettings, collection, metaData)
        end
        -- if this is a publishedCollectionSet then need to check for special collection rename that and update photos in it
        if collection:type() == "LrPublishedCollectionSet" then
            -- check for special collection within collectionset and rename that, and check meta of photos in that collection
            pwFunctions.updateMetaDataforCollectionSet(publishSettings, collection, metaData)
        end
    else
        LrTasks.startAsyncTask(function()
            LrFunctionContext.callWithContext("revertRename", function(context)
                local cat = LrApplication.activeCatalog()
                cat:withWriteAccessDo("Revert failed rename", function()
                    collection:setName(oldName)
                end)
            end)
        end)
        LrDialogs.message(
            "Rename Failed",
            "The Piwigo rename failed (" .. callStatus.statusMsg .. ").\nThe collection name has been reverted.",
            "warning"
        )
    end
end

-- ************************************************
function PublishTask.deletePublishedCollection(publishSettings, info)
    log:info("PublishTask.deletePublishedCollection")

    local publishService = info.publishService
    local publishCollection = info.publishedCollection
    if not publishService then
        log:info('deletePublishedCollection - publishSettings:\n' ..
            utils.serialiseVar(utils.anonymisePropertyTable(publishSettings)))
        utils.handleError('deletePublishedCollection - cannot connect find publishService')
        return nil
    end
    -- serviceState is a global table containing publishService specific statusData
    local serviceState = PWStatusManager.getServiceState(publishService)
    if serviceState.PiwigoBusy then
        -- pwigo processing another request - throw error to stop delete and let user try again later
        error("Piwigo Publisher is busy. Please try later.")
    end

    -- called for both collections and collectionsets
    local rv
    local callStatus = {}
    callStatus.status = false
    local catToDelete = info.remoteId



    -- check for special collections and do not delete Piwigo album if so
    local thisName = info.name
    local thisRemoteId = info.remoteId
    local parentName = ""
    local parentRemoteId = ""
    local parents = info.parents
    if #parents > 0 then
        parentName = parents[#parents].name
        parentRemoteId = parents[#parents].remoteCollectionId
    end

    if parentRemoteId == thisRemoteId then
        -- this is a special collection with the same remote id as it's parent so do not delete remote album
        -- check photos in collection and remove them from Piwigo
        if publishCollection:type() == "LrPublishedCollection" then
            local photosInCollection = publishCollection:getPublishedPhotos()
            for p, thisPhoto in pairs(photosInCollection) do
                log:info("PublishTask.deletePublishedCollection - delete photo " .. thisPhoto:getRemoteId())
                local pwImageID = thisPhoto:getRemoteId() or ""
                if pwImageID ~= "" then
                    -- delete photo from piwigo
                    local rtnStatus = pwFunctions.deletePhoto(publishSettings, thisRemoteId, pwImageID, callStatus)
                end
            end
        end
        --LrDialogs.message("Delete Album","Special Collection - no Piwigo album to delete.", "warning")
        return true
    end

    if utils.nilOrEmpty(catToDelete) then
        LrDialogs.message("Delete Album", "This collection has no associated Piwigo album to delete.", "warning")
        return true
    end

    local metaData = {
        catToDelete = catToDelete,
        publishService = publishService
    }

    -- pwg.categories.delete also deletes every sub-album of this album on Piwigo, and the
    -- photos that are in no other album. Keep the albums on Piwigo if another collection
    -- still uses one of them: a second collection linked to the same album, or a
    -- collection whose album is below this one on Piwigo but elsewhere in Lightroom.
    -- Lightroom reverts the delete in the catalog when this function throws an error.
    if not PWConnectionManager.ensureConnection(publishSettings) then
        LrErrors.throwUserError("Cannot connect to Piwigo to delete album " .. tostring(catToDelete))
    end
    local gotCats, albumsToDelete = pwFunctions.pwCategoriesGet(publishSettings, catToDelete)

    if not gotCats then
        LrErrors.throwUserError("Cannot read album " .. tostring(catToDelete) .. " from Piwigo")
    end
    local albumNames = {} -- album id (string) -> album name, for this album and its sub-albums
    for _, cat in ipairs(albumsToDelete or {}) do
        albumNames[tostring(cat.id)] = cat.name or ""
    end
    local excludeIds = {}
    addSubtreeIds(publishCollection, excludeIds)
    local usedBy = findCollectionsUsingAlbums(albumNames, publishSettings.host, excludeIds)
    if #usedBy > 0 then
        local lines = {}
        for i, use in ipairs(usedBy) do
            lines[i] = '"' .. albumNames[use.albumId] .. '" (' .. use.albumId .. "): " .. use.usedBy
        end
        local maxListed = 10
        local listed = {}
        for i = 1, math.min(#lines, maxListed) do
            listed[i] = lines[i]
        end
        if #lines > maxListed then
            table.insert(listed, "... and " .. (#lines - maxListed) .. " more")
        end
        local thisAlbum = '"' .. (albumNames[tostring(catToDelete)] or "") .. '" (' .. tostring(catToDelete) .. ")"
        log:warn("PublishTask.deletePublishedCollection - keeping Piwigo album " .. thisAlbum ..
            ", albums still used by other collections:\n" .. table.concat(lines, "\n"))
        LrDialogs.message("Piwigo album kept",
            "The collection " .. thisName .. " is deleted in Lightroom only. Its Piwigo album " .. thisAlbum ..
            " and all its sub-albums are kept, because these albums are still used by other collections:\n" ..
            table.concat(listed, "\n"),
            "warning")
        return true
    end

    rv = pwFunctions.pwCategoriesDelete(publishSettings, info, metaData, callStatus)
    if not callStatus.status then
        LrErrors.throwUserError("Cannot delete Piwigo album " .. tostring(catToDelete) .. ": " ..
            (callStatus.statusMsg or "unknown error"))
    end
    return true
end

-- ************************************************
function PublishTask.goToPublishedCollection(publishSettings, info)
    log:info("PublishTask.goToPublishedCollection")
    --local remoteId = info.remoteId or ""
end

-- ************************************************
function PublishTask.goToPublishedPhoto(publishSettings, info)
    log:info("PublishTask.goToPublishedPhoto")
    --local remoteId = info.remoteId or ""
end
