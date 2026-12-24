<?php

if (!defined('PHPWG_ROOT_PATH')) {
    return;
}

define('PP_PIWIGO_LRC_CATEGORIES_METHOD_SETSORTORDER', 'pwg.piwigopublish.categories.setSortOrder');
define('PP_PIWIGO_LRC_VIDEO_METHOD_GET_CONFIG', 'pwg.piwigopublish.video.getConfig');
define('PP_PIWIGO_LRC_VIDEO_METHOD_ENABLE_SUPPORT', 'pwg.piwigopublish.video.enableSupport');

define('PP_PIWIGO_LRC_VIDEO_CONF_START', '// --- PiwigoPublish LRC Companion: video upload support (managed) ---');
define('PP_PIWIGO_LRC_VIDEO_CONF_END', '// --- /PiwigoPublish LRC Companion: video upload support (managed) ---');

// Normalizes and validates album image_order input into a safe canonical format.
function pp_piwigo_lrc_normalize_image_order($raw)
{
    $value = preg_replace('/\s+/', ' ', trim((string)$raw));
    if ($value === '') {
        return null;
    }

    $parts = explode(' ', $value);
    $field = strtolower($parts[0]);

    if ($field === 'random' && count($parts) === 1) {
        return 'random';
    }

    $allowed_fields = array(
        'rank',
        'id',
        'file',
        'name',
        'date_available',
        'date_creation',
        'hit',
        'average_rate',
    );

    if (!in_array($field, $allowed_fields, true)) {
        return null;
    }

    $direction = 'ASC';
    if (count($parts) > 1) {
        $candidate = strtoupper($parts[1]);
        if ($candidate !== 'ASC' && $candidate !== 'DESC') {
            return null;
        }
        $direction = $candidate;
    }

    return $field . ' ' . $direction;
}

// Registers plugin-specific web service methods with the Piwigo WS service.
function pp_piwigo_lrc_ws_add_methods($arr)
{
    // Registers all plugin-specific WS methods in a single place.
    $service = null;
    if (is_array($arr) && isset($arr[0]) && is_object($arr[0])) {
        $service = $arr[0];
    } elseif (is_object($arr)) {
        $service = $arr;
    }

    if ($service === null || !method_exists($service, 'addMethod')) {
        return;
    }

    $service->addMethod(
        PP_PIWIGO_LRC_CATEGORIES_METHOD_SETSORTORDER,
        'pp_piwigo_lrc_ws_categories_setSortOrder',
        array(
            'category_id' => array('desc' => 'Numeric album ID'),
            'image_order' => array('desc' => 'Sort expression, e.g. "rank ASC"'),
            'pwg_token' => array('desc' => 'CSRF protection token'),
        ),
        'Sets the image_order for a category. Preferred namespaced method from the PiwigoPublish LRC plugin.',
        null,
        array('post_only' => true, 'admin_only' => true)
    );

    $service->addMethod(
        PP_PIWIGO_LRC_VIDEO_METHOD_GET_CONFIG,
        'pp_piwigo_lrc_ws_video_getConfig',
        array(
            'pwg_token' => array('desc' => 'CSRF protection token'),
        ),
        'Returns server diagnostics and video-readiness configuration.',
        null,
        array('admin_only' => true)
    );

    $service->addMethod(
        PP_PIWIGO_LRC_VIDEO_METHOD_ENABLE_SUPPORT,
        'pp_piwigo_lrc_ws_video_enableSupport',
        array(
            'pwg_token' => array('desc' => 'CSRF protection token'),
        ),
        'Enables safe video upload support in local config without removing existing extensions.',
        null,
        array('post_only' => true, 'admin_only' => true)
    );
}

// Handles the WS request that updates a category image sort order.
function pp_piwigo_lrc_ws_categories_setSortOrder($params, &$service)
{
    // checks for security token before proceeding
    if (get_pwg_token() != $params['pwg_token']) {
        return new PwgError(403, 'Invalid security token');
    }

    // check webmaster privileges
    $err = pp_piwigo_lrc_assert_webmaster();
    if ($err !== null) {
        return $err;
    }

    // Validates and stores the requested category image sort expression.
    $category_id = isset($params['category_id']) ? (int)$params['category_id'] : 0;
    if ($category_id <= 0) {
        return new PwgError(403, 'Invalid category_id value');
    }

    $raw = isset($params['image_order']) ? $params['image_order'] : '';
    $normalized = pp_piwigo_lrc_normalize_image_order($raw);
    if ($normalized === null) {
        return new PwgError(403, 'Invalid image_order value: ' . $raw);
    }

    single_update(
        CATEGORIES_TABLE,
        array('image_order' => $normalized),
        array('id' => $category_id)
    );
    return array('image_order' => $normalized);
}

function pp_piwigo_lrc_ws_video_getConfig($params, &$service)
{
    // checks for security token before proceeding
    if (get_pwg_token() != $params['pwg_token']) {
        return new PwgError(403, 'Invalid security token');
    }
    // Returns diagnostic data for the admin UI and client-side setup checks.
    $err = pp_piwigo_lrc_assert_webmaster();
    if ($err !== null) {
        return $err;
    }

    return pp_piwigo_lrc_collect_video_diagnostics();
}

function pp_piwigo_lrc_ws_video_enableSupport($params, &$service)
{
    // checks for security token before proceeding
    if (get_pwg_token() != $params['pwg_token']) {
        return new PwgError(403, 'Invalid security token');
    }
    // Applies safe, idempotent video upload settings to local config.
    $err = pp_piwigo_lrc_assert_webmaster();
    if ($err !== null) {
        return $err;
    }

    return pp_piwigo_lrc_enable_video_support();
}

function pp_piwigo_lrc_assert_webmaster()
{
    // Restricts sensitive actions to webmaster accounts.
    if (function_exists('is_webmaster') && is_webmaster()) {
        return null;
    }

    return new PwgError(403, 'This method is restricted to webmasters.');
}

function pp_piwigo_lrc_collect_video_diagnostics()
{
    // Aggregates runtime, toolchain, and Piwigo video configuration details.
    global $conf;

    $result = array();

    $disabled_functions = array_map('trim', explode(',', ini_get('disable_functions')));
    $exec_available = function_exists('exec') && !in_array('exec', $disabled_functions, true);

    $result['php'] = array(
        'version' => PHP_VERSION,
        'memory_limit' => ini_get('memory_limit'),
        'upload_max_filesize' => ini_get('upload_max_filesize'),
        'post_max_size' => ini_get('post_max_size'),
        'max_execution_time' => ini_get('max_execution_time'),
        'max_input_time' => ini_get('max_input_time'),
        'max_file_uploads' => ini_get('max_file_uploads'),
        'exec_available' => $exec_available,
        'disabled_functions' => $exec_available ? '' : ini_get('disable_functions'),
    );

    $gfx = array('gd' => false, 'imagick' => false);

    if (function_exists('gd_info')) {
        $gd = gd_info();
        $gfx['gd'] = array(
            'version' => isset($gd['GD Version']) ? $gd['GD Version'] : 'unknown',
            'jpeg' => !empty($gd['JPEG Support']),
            'png' => !empty($gd['PNG Support']),
            'webp' => !empty($gd['WebP Support']),
        );
    }

    if (extension_loaded('imagick')) {
        try {
            $ver = Imagick::getVersion();
            $gfx['imagick'] = array(
                'version' => isset($ver['versionString']) ? $ver['versionString'] : 'unknown',
            );
        } catch (Exception $e) {
            $gfx['imagick'] = array('version' => 'error: ' . $e->getMessage());
        }
    }
    $result['graphics'] = $gfx;

    if ($exec_available) {
        $result['ffmpeg'] = pp_piwigo_lrc_detect_tool('ffmpeg', '-version');
        $result['ffprobe'] = pp_piwigo_lrc_detect_tool('ffprobe', '-version');
        $result['exiftool'] = pp_piwigo_lrc_detect_tool('exiftool', '-ver');
        $result['mediainfo'] = pp_piwigo_lrc_detect_tool('mediainfo', '--Version');
    } else {
        $notice = 'exec() is disabled by PHP configuration';
        $result['ffmpeg'] = array('installed' => false, 'notice' => $notice);
        $result['ffprobe'] = array('installed' => false, 'notice' => $notice);
        $result['exiftool'] = array('installed' => false, 'notice' => $notice);
        $result['mediainfo'] = array('installed' => false, 'notice' => $notice);
    }

    $upload_all = isset($conf['upload_form_all_types']) ? (bool)$conf['upload_form_all_types'] : false;
    $file_ext = isset($conf['file_ext']) ? $conf['file_ext'] : array();
    $pic_ext = isset($conf['picture_ext']) ? $conf['picture_ext'] : array();
    $video_exts = pp_piwigo_lrc_supported_video_extensions();
    $found_video_exts = array_values(array_intersect($file_ext, $video_exts));

    $result['piwigo'] = array(
        'version' => PHPWG_VERSION,
        'upload_form_all_types' => $upload_all,
        'file_ext' => $file_ext,
        'picture_ext' => $pic_ext,
        'video_ext_configured' => $found_video_exts,
        'video_ready' => $upload_all && !empty($found_video_exts),
        'local_config_writable' => pp_piwigo_lrc_is_local_config_writable(),
    );

    $videojs = pp_piwigo_lrc_detect_videojs_plugin();
    $result['videojs'] = $videojs;

    $result['server'] = array(
        'os' => PHP_OS,
        'software' => isset($_SERVER['SERVER_SOFTWARE']) ? $_SERVER['SERVER_SOFTWARE'] : 'unknown',
    );

    return $result;
}

function pp_piwigo_lrc_enable_video_support()
{
    // Writes a managed config block that preserves existing extension settings.
    global $conf;

    $config_path = PHPWG_ROOT_PATH . 'local/config/config.inc.php';

    if (!pp_piwigo_lrc_is_local_config_writable()) {
        return array(
            'status' => 'error',
            'message' => 'Cannot write to ' . $config_path . '. Check file permissions.',
        );
    }

    $upload_all = isset($conf['upload_form_all_types']) ? (bool)$conf['upload_form_all_types'] : false;
    $file_ext = isset($conf['file_ext']) ? $conf['file_ext'] : array();
    $required_video_exts = pp_piwigo_lrc_default_video_extensions();
    $found = array_intersect($file_ext, $required_video_exts);

    if ($upload_all && count($found) >= count($required_video_exts)) {
        return array(
            'status' => 'already_configured',
            'message' => 'Video support is already enabled.',
        );
    }

    $content = '';
    if (file_exists($config_path)) {
        $content = file_get_contents($config_path);
        if ($content === false) {
            return array(
                'status' => 'error',
                'message' => 'Failed to read ' . $config_path,
            );
        }
    }

    $new_content = pp_piwigo_lrc_apply_video_config_block($content, $required_video_exts);
    $written = @file_put_contents($config_path, $new_content);
    if ($written === false) {
        return array(
            'status' => 'error',
            'message' => 'Failed to write to ' . $config_path,
        );
    }

    return array(
        'status' => 'ok',
        'message' => 'Video support has been enabled. Existing file extensions were preserved and required video extensions were added.',
    );
}

function pp_piwigo_lrc_apply_video_config_block($content, $video_extensions)
{
    // Inserts or refreshes a managed local-config block for video support.
    $lines = array();
    $lines[] = PP_PIWIGO_LRC_VIDEO_CONF_START;
    $lines[] = "\$conf['upload_form_all_types'] = true;";
    $lines[] = "\$conf['file_ext'] = array_values(array_unique(array_merge(";
    $lines[] = "    isset(\$conf['file_ext']) ? \$conf['file_ext'] : array(),";
    $lines[] = "    array('" . implode("', '", $video_extensions) . "')";
    $lines[] = ")));";
    $lines[] = PP_PIWIGO_LRC_VIDEO_CONF_END;
    $block = implode("\n", $lines);

    $php_open_tag = '<' . '?php';
    $php_close_tag = '?' . '>';

    $trimmed = rtrim((string)$content);
    if ($trimmed !== '' && substr($trimmed, -2) === $php_close_tag) {
        $trimmed = rtrim(substr($trimmed, 0, -2));
    }

    if ($trimmed === '' || strpos($trimmed, $php_open_tag) === false) {
        return $php_open_tag . "\n\n" . $block . "\n";
    }

    $pattern = '/' . preg_quote(PP_PIWIGO_LRC_VIDEO_CONF_START, '/') . '.*?' . preg_quote(PP_PIWIGO_LRC_VIDEO_CONF_END, '/') . '/s';
    if (preg_match($pattern, $trimmed)) {
        return preg_replace($pattern, $block, $trimmed, 1) . "\n";
    }

    return $trimmed . "\n\n" . $block . "\n";
}

function pp_piwigo_lrc_is_local_config_writable()
{
    // Checks if local config can be created or updated by the plugin.
    $config_path = PHPWG_ROOT_PATH . 'local/config/config.inc.php';
    if (file_exists($config_path)) {
        return is_writable($config_path);
    }

    $dir = dirname($config_path);
    return is_dir($dir) && is_writable($dir);
}

function pp_piwigo_lrc_detect_tool($name, $version_flag)
{
    // Detects an executable and collects a one-line version string.
    $result = array('installed' => false);

    $path = pp_piwigo_lrc_find_executable($name);
    if ($path === false) {
        return $result;
    }

    $result['installed'] = true;
    $result['path'] = $path;

    $output = array();
    @exec(escapeshellarg($path) . ' ' . $version_flag . ' 2>&1', $output);
    if (!empty($output)) {
        $result['version'] = trim($output[0]);
    }

    return $result;
}

function pp_piwigo_lrc_find_executable($name)
{
    // Locates executables from PATH first, then common fallback directories.
    $cmd = (defined('PHP_OS_FAMILY') && PHP_OS_FAMILY === 'Windows') ? 'where' : 'which';
    $output = array();
    $return_var = -1;
    @exec($cmd . ' ' . escapeshellarg($name) . ' 2>&1', $output, $return_var);

    if ($return_var === 0 && !empty($output)) {
        return trim($output[0]);
    }

    $paths = array(
        '/usr/bin/',
        '/usr/local/bin/',
        '/opt/bin/',
        '/opt/local/bin/',
        '/snap/bin/',
    );

    foreach ($paths as $path) {
        if (file_exists($path . $name)) {
            return $path . $name;
        }
    }

    return false;
}

function pp_piwigo_lrc_detect_videojs_plugin()
{
    // Detects whether a VideoJS-like plugin is installed and currently active.
    global $plugins;

    $result = array(
        'installed' => false,
        'active' => false,
        'name' => '',
    );

    if (!empty($plugins)) {
        foreach ($plugins as $pid => $pdata) {
            $name = isset($pdata['name']) ? $pdata['name'] : $pid;
            if (pp_piwigo_lrc_is_videojs_identifier($pid) || pp_piwigo_lrc_is_videojs_identifier($name)) {
                $result['installed'] = true;
                $result['active'] = true;
                $result['name'] = $name;
                return $result;
            }
        }
    }

    $query = 'SELECT id, state FROM ' . PLUGINS_TABLE;
    $db_result = pwg_query($query);
    while ($row = pwg_db_fetch_assoc($db_result)) {
        if (pp_piwigo_lrc_is_videojs_identifier($row['id'])) {
            $result['installed'] = true;
            $result['active'] = (isset($row['state']) && $row['state'] === 'active');
            $result['name'] = $row['id'];
            return $result;
        }
    }

    return $result;
}

function pp_piwigo_lrc_is_videojs_identifier($str)
{
    // Matches likely VideoJS plugin IDs and names.
    $s = strtolower((string)$str);
    return strpos($s, 'videojs') !== false || strpos($s, 'video_js') !== false;
}

function pp_piwigo_lrc_default_video_extensions()
{
    // Defines the required extension set for automatic enablement.
    return array('mp4', 'm4v', 'ogg', 'ogv', 'webm');
}

function pp_piwigo_lrc_supported_video_extensions()
{
    // Defines the broader extension list used for readiness diagnostics.
    return array('mp4', 'm4v', 'ogg', 'ogv', 'webm', 'webmv', 'mpg', 'mpeg', 'mov', 'avi');
}
