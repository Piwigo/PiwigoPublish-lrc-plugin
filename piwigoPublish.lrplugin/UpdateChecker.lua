--[[
    UpdateChecker.lua

    Auto-update functionality for Piwigo Publisher plugin
    Checks GitHub Releases API for new versions

    Copyright (C) 2024 Fiona Boston <fiona@fbphotography.uk>.
    Copyright (C) 2026 Julien Moreau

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

local LrHttp = import 'LrHttp'
local LrTasks = import 'LrTasks'
local LrDialogs = import 'LrDialogs'
local LrDate = import 'LrDate'

local UpdateChecker = {}

-- Configuration
UpdateChecker.GITHUB_OWNER = "Piwigo"
UpdateChecker.GITHUB_REPO = "PiwigoPublish-lrc-plugin"
UpdateChecker.CHECK_INTERVAL_DAYS = 1

-- *************************************************
function UpdateChecker.parseVersion(versionStr)
    -- Converts a SemVer string ("2.1.0" or "v2.1.0") to a comparable number:
    -- major * 1000000 + minor * 1000 + patch. Returns nil if it is not a SemVer string.
    if not versionStr or versionStr == "" then
        return nil
    end

    local s = tostring(versionStr):gsub("^[vV]", "")
    local major, minor, patch = s:match("^(%d+)%.(%d+)%.(%d+)")
    if not major then
        return nil
    end
    return tonumber(major) * 1000000 + tonumber(minor) * 1000 + tonumber(patch)
end

-- *************************************************
function UpdateChecker.extractMajorVersion(versionStr)
    -- Returns the major version number of a SemVer string, or nil if it is not SemVer.
    if not UpdateChecker.parseVersion(versionStr) then
        return nil
    end
    local s = tostring(versionStr):gsub("^[vV]", "")
    local major, minor, revision = s:match("^(%d+)%.(%d+)%.(%d+)")
    return tonumber(major)
end

-- *************************************************
local releaseCache = { time = 0, releases = nil }
local CACHE_SECONDS = 60

local function fetchReleases()
    -- Returns the decoded GitHub releases list, or nil on error.
    -- A short cache lets the update check and the major-version notice share one request.
    if releaseCache.releases and (LrDate.currentTime() - releaseCache.time) < CACHE_SECONDS then
        return releaseCache.releases
    end
    local url = string.format(
        "https://api.github.com/repos/%s/%s/releases?per_page=100",
        UpdateChecker.GITHUB_OWNER,
        UpdateChecker.GITHUB_REPO
    )

    log:info("UpdateChecker.fetchAndFilterReleases - fetching: " .. url)

    local response, headers = LrHttp.get(url, {
        { field = "Accept",     value = "application/vnd.github.v3+json" },
        { field = "User-Agent", value = "PiwigoPublish-Lightroom-Plugin" }
    })

    log:info("UpdateChecker.fetchAndFilterReleases - HTTP status: " .. tostring(headers and headers.status))

    if not response or (headers and headers.status ~= 200) then
        log:info("UpdateChecker.fetchAndFilterReleases - failed to fetch releases")
        return nil
    end

    local ok, releases = pcall(function() return JSON:decode(response) end)
    if not ok or type(releases) ~= "table" then
        log:info("UpdateChecker.fetchAndFilterReleases - failed to parse JSON")
        return nil
    end

    releaseCache.time = LrDate.currentTime()
    releaseCache.releases = releases
    return releases
end

-- *************************************************
function UpdateChecker.fetchAndFilterReleases(targetMajor)
    -- Returns published SemVer releases whose major version matches targetMajor (empty array on error).
    local releases = fetchReleases() or {}
    local filtered = {}
    for _, release in ipairs(releases) do
        local tag = release.tag_name
        if tag and not release.draft and not release.prerelease and not tag:find("%-") then
            local major = UpdateChecker.extractMajorVersion(tag)
            if major and major == targetMajor then
                table.insert(filtered, release)
                log:info("UpdateChecker.fetchAndFilterReleases - matched: " .. tag .. " (major=" .. major .. ")")
            else
                -- log:info("UpdateChecker.fetchAndFilterReleases - filtered out: " .. tag)
            end
        end
    end

    return filtered
end

-- *************************************************
function UpdateChecker.shouldCheckForUpdates()
    -- Returns true if enough time has passed since last check
    local lastCheck = prefs.lastUpdateCheck or 0
    local now = LrDate.currentTime()
    local daysSinceCheck = (now - lastCheck) / (24 * 60 * 60)

    log:info("UpdateChecker.shouldCheckForUpdates - days since last check: " .. string.format("%.1f", daysSinceCheck))

    return daysSinceCheck >= UpdateChecker.CHECK_INTERVAL_DAYS
end

-- *************************************************
function UpdateChecker.checkForUpdates(silent)
    log:info("UpdateChecker.checkForUpdates - silent: " .. tostring(silent))

    LrTasks.startAsyncTask(function()
        -- Update last check timestamp
        prefs.lastUpdateCheck = LrDate.currentTime()

        -- Get installed version and extract major version
        local installedMajor = UpdateChecker.extractMajorVersion(pluginVersion)
        log:info("UpdateChecker.checkForUpdates - installed version: " .. pluginVersion .. ", major: " .. tostring(installedMajor))

        if not installedMajor then
            log:info("UpdateChecker.checkForUpdates - installed version is not SemVer, skipping check")
            return
        end

        -- Fetch all releases and filter by major version
        local filteredReleases = UpdateChecker.fetchAndFilterReleases(installedMajor)

        if #filteredReleases == 0 then
            log:info("UpdateChecker.checkForUpdates - no releases found for major version " .. installedMajor)
            if not silent then
                LrDialogs.message(
                    "No Updates Available",
                    string.format("You are running the latest version (%s).", pluginVersion),
                    "info"
                )
            end
            return
        end

        -- Find the highest version in filtered releases
        local bestRelease = nil
        local bestNum = 0
        for _, release in ipairs(filteredReleases) do
            local relNum = UpdateChecker.parseVersion(release.tag_name)
            if relNum and relNum > bestNum then
                bestNum = relNum
                bestRelease = release
            end
        end

        if not bestRelease then
            log:info("UpdateChecker.checkForUpdates - failed to parse filtered releases")
            if not silent then
                LrDialogs.message(
                    "Update Check Failed",
                    "Could not parse release information from GitHub.",
                    "warning"
                )
            end
            return
        end

        -- Extract version info from best match
        local remoteVersion = bestRelease.tag_name

        log:info("UpdateChecker.checkForUpdates - best remote version: " .. remoteVersion)
        log:info("UpdateChecker.checkForUpdates - current version: " .. pluginVersion)

        local currentNum = UpdateChecker.parseVersion(pluginVersion)
        local updateAvailable = currentNum ~= nil and bestNum > currentNum
        log:info("UpdateChecker.checkForUpdates - update available: " .. tostring(updateAvailable))

        -- Store latest version found so the Plugin Manager status stays accurate
        prefs.latestVersion = remoteVersion

        if updateAvailable then
            -- New version available
            local changelog = bestRelease.body or "No changelog available."
            -- Truncate changelog if too long
            if #changelog > 500 then
                changelog = changelog:sub(1, 500) .. "..."
            end

            local downloadUrl = bestRelease.html_url or
                string.format("https://github.com/%s/%s/releases/latest",
                    UpdateChecker.GITHUB_OWNER, UpdateChecker.GITHUB_REPO)

            -- Store for later use
            prefs.latestVersionUrl = downloadUrl

            log:info("UpdateChecker.checkForUpdates - new version available!")

            local result = LrDialogs.confirm(
                "Update Available",
                string.format(
                    "A new version of Piwigo Publisher is available!\n\n" ..
                    "Current version: %s\n" ..
                    "New version: %s\n\n" ..
                    "Changes:\n%s\n\n" ..
                    "Would you like to download it now?",
                    pluginVersion,
                    remoteVersion,
                    changelog
                ),
                "Download",
                "Later"
            )

            if result == "ok" then
                UpdateChecker.openDownloadPage(downloadUrl)
            end
        else
            log:info("UpdateChecker.checkForUpdates - already up to date")
            if not silent then
                LrDialogs.message(
                    "No Updates Available",
                    string.format("You are running the latest version (%s).", pluginVersion),
                    "info"
                )
            end
        end
    end)
end

-- *************************************************
function UpdateChecker.checkForMajorVersionNotice(silent)
    local installedMajor = UpdateChecker.extractMajorVersion(pluginVersion)
    if not installedMajor then return end

    local nextMajor = installedMajor + 1
    local flag = "notifiedMajor" .. nextMajor
    -- start-up checks tell the user once; a manual check always reports
    if silent and prefs[flag] then return end

    local releases = UpdateChecker.fetchAndFilterReleases(nextMajor)

    if releases and #releases > 0 then
        prefs[flag] = true
        LrDialogs.message(
            "New Major Version Available",
            string.format(
                "Piwigo Publisher v%d.x is now available.\n\n" ..
                "This is a major upgrade that may include breaking changes — please read the release notes before installing.\n\n" ..
                "Major bugs discovered in v%d.x will continue to be fixed and patched, but no new functionality will be added.",
                nextMajor, installedMajor
            ),
            "info"
        )
    end
end

-- *************************************************
function UpdateChecker.openDownloadPage(url)
    log:info("UpdateChecker.openDownloadPage - opening: " .. url)
    LrHttp.openUrlInBrowser(url)

    LrDialogs.message(
        "Download Started",
        "The download page has been opened in your browser.\n\n" ..
        "After downloading:\n" ..
        "1. Quit Lightroom Classic\n" ..
        "2. Replace the plugin folder with the new version\n" ..
        "3. Restart Lightroom Classic",
        "info"
    )
end

-- *************************************************
function UpdateChecker.getUpdateStatus()
    -- Returns a status string for display in Plugin Manager
    local latestVersion = prefs.latestVersion
    local currentNum = UpdateChecker.parseVersion(pluginVersion)
    local latestNum = UpdateChecker.parseVersion(latestVersion)

    -- a stored value that isn't SemVer (e.g. an old date-based version) is ignored
    if not latestNum or not currentNum then
        return "Not checked yet"
    elseif latestNum > currentNum then
        return string.format("Update available: %s", latestVersion)
    else
        return "Up to date"
    end
end

return UpdateChecker
