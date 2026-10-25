<?php
defined('PHPWG_ROOT_PATH') or die('Hacking attempt!');

if (!function_exists('is_webmaster') || !is_webmaster()) {
  die('Access denied.');
}

include_once(PHPWG_ROOT_PATH . 'admin/include/tabsheet.class.php');
include_once(dirname(__FILE__) . '/ws_functions.inc.php');

global $template, $page;

$page['tab'] = isset($_GET['tab']) ? $_GET['tab'] : 'video';

$tabsheet = new tabsheet();
$tabsheet->add('video', 'Video', get_admin_plugin_menu_link(dirname(__FILE__) . '/admin.php') . '&tab=video');
$tabsheet->add('server', 'Server', get_admin_plugin_menu_link(dirname(__FILE__) . '/admin.php') . '&tab=server');
$tabsheet->select($page['tab']);
$tabsheet->assign();

$action_status = null;
$action_message = null;

if (isset($_POST['action']) && $_POST['action'] === 'enable_video_support') {
  check_pwg_token();
  $result = pp_piwigo_lrc_enable_video_support();
  $action_status = isset($result['status']) ? $result['status'] : 'error';
  $action_message = isset($result['message']) ? $result['message'] : 'Unknown error.';
}

$diag = pp_piwigo_lrc_collect_video_diagnostics();

$php = isset($diag['php']) ? $diag['php'] : array();
$graphics = isset($diag['graphics']) ? $diag['graphics'] : array();
$ffmpeg = isset($diag['ffmpeg']) ? $diag['ffmpeg'] : array('installed' => false);
$ffprobe = isset($diag['ffprobe']) ? $diag['ffprobe'] : array('installed' => false);
$exiftool = isset($diag['exiftool']) ? $diag['exiftool'] : array('installed' => false);
$mediainfo = isset($diag['mediainfo']) ? $diag['mediainfo'] : array('installed' => false);
$piwigo = isset($diag['piwigo']) ? $diag['piwigo'] : array();
$videojs = isset($diag['videojs']) ? $diag['videojs'] : array('installed' => false, 'active' => false, 'name' => '');
$server = isset($diag['server']) ? $diag['server'] : array();

$exec_available = !empty($php['exec_available']);
$upload_all = !empty($piwigo['upload_form_all_types']);
$video_exts = isset($piwigo['video_ext_configured']) ? $piwigo['video_ext_configured'] : array();
$video_ready = !empty($piwigo['video_ready']);
$config_writable = !empty($piwigo['local_config_writable']);

$lrc_theme = 'clear';
if (function_exists('userprefs_get_param')) {
  $lrc_theme = (userprefs_get_param('admin_theme', 'clear') === 'roma') ? 'dark' : 'clear';
}

$template->assign(array(
  'LRC_ADMIN_URL' => get_admin_plugin_menu_link(dirname(__FILE__) . '/admin.php'),
  'PWG_TOKEN' => get_pwg_token(),
  'LRC_TAB' => $page['tab'],

  'LRC_ACTION_STATUS' => $action_status,
  'LRC_ACTION_MESSAGE' => $action_message,

  'LRC_PHP_VERSION' => isset($php['version']) ? $php['version'] : 'unknown',
  'LRC_PHP_MEM' => isset($php['memory_limit']) ? $php['memory_limit'] : 'unknown',
  'LRC_PHP_UPLOAD' => isset($php['upload_max_filesize']) ? $php['upload_max_filesize'] : 'unknown',
  'LRC_PHP_POST' => isset($php['post_max_size']) ? $php['post_max_size'] : 'unknown',
  'LRC_PHP_MAXTIME' => isset($php['max_execution_time']) ? $php['max_execution_time'] : 'unknown',
  'LRC_PHP_EXEC' => $exec_available,
  'LRC_PHP_EXEC_NOTE' => $exec_available ? '' : 'exec() is disabled - contact your hosting provider',

  'LRC_GD' => isset($graphics['gd']['version']) ? $graphics['gd']['version'] : false,
  'LRC_IMAGICK' => isset($graphics['imagick']['version']) ? $graphics['imagick']['version'] : false,

  'LRC_FFMPEG_OK' => !empty($ffmpeg['installed']),
  'LRC_FFMPEG_VER' => !empty($ffmpeg['installed']) ? (isset($ffmpeg['version']) ? $ffmpeg['version'] : 'Installed') : (isset($ffmpeg['notice']) ? $ffmpeg['notice'] : 'Not found'),
  'LRC_FFPROBE_OK' => !empty($ffprobe['installed']),
  'LRC_FFPROBE_VER' => !empty($ffprobe['installed']) ? (isset($ffprobe['version']) ? $ffprobe['version'] : 'Available') : (isset($ffprobe['notice']) ? $ffprobe['notice'] : 'Not found'),
  'LRC_EXIFTOOL_OK' => !empty($exiftool['installed']),
  'LRC_EXIFTOOL_VER' => !empty($exiftool['installed']) ? (isset($exiftool['version']) ? $exiftool['version'] : 'Installed') : (isset($exiftool['notice']) ? $exiftool['notice'] : 'Not found'),
  'LRC_MEDIAINFO_OK' => !empty($mediainfo['installed']),
  'LRC_MEDIAINFO_VER' => !empty($mediainfo['installed']) ? (isset($mediainfo['version']) ? $mediainfo['version'] : 'Installed') : (isset($mediainfo['notice']) ? $mediainfo['notice'] : 'Not found'),
  'LRC_FFMPEG_NO_TPL' => (empty($ffmpeg['installed']) && !isset($ffmpeg['notice'])),

  'LRC_PIWIGO_VER' => isset($piwigo['version']) ? $piwigo['version'] : PHPWG_VERSION,
  'LRC_UPLOAD_ALL' => $upload_all,
  'LRC_VIDEO_EXTS' => implode(', ', $video_exts),
  'LRC_VIDEO_READY' => $video_ready,
  'LRC_CFG_WRITABLE' => $config_writable,

  'LRC_VJS_INSTALLED' => !empty($videojs['installed']),
  'LRC_VJS_ACTIVE' => !empty($videojs['active']),
  'LRC_VJS_NAME' => isset($videojs['name']) ? $videojs['name'] : '',

  'LRC_THEME' => $lrc_theme,

  'LRC_OS' => isset($server['os']) ? $server['os'] : PHP_OS,
  'LRC_WEBSERVER' => isset($server['software']) ? $server['software'] : 'unknown',
));

$template->set_filenames(array(
  'plugin_admin_content' => dirname(__FILE__) . '/admin.tpl',
));
$template->assign_var_from_handle('ADMIN_CONTENT', 'plugin_admin_content');
