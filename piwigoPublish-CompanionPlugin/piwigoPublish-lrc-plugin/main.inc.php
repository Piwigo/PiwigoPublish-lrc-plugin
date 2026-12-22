<?php
/*
Plugin Name: PiwigoPublish LrC Companion
Version: 2.0.0
Description: Server-side companion plugin for PiwigoPublish Lightroom with sort and video support services.
Plugin URI: https://github.com/Piwigo/PiwigoPublish-lrc-plugin
Author: Fiona Boston
Author URI: http://gallery.coastwisesomerset.org.uk
Has Settings: webmaster
*/

if (!defined('PHPWG_ROOT_PATH')) {
    return;
}

define('PP_PIWIGO_LRC_ID', basename(dirname(__FILE__)));
define('PP_PIWIGO_LRC_PLUGIN_VERSION', '3.0.0');
define('PP_PIWIGO_LRC_DEBUG', false);
define('PP_PIWIGO_LRC_PATH', PHPWG_PLUGINS_PATH . PP_PIWIGO_LRC_ID . '/');

add_event_handler(
    'ws_add_methods',
    'pp_piwigo_lrc_ws_add_methods',
    EVENT_HANDLER_PRIORITY_NEUTRAL,
    PP_PIWIGO_LRC_PATH . 'ws_functions.inc.php'
);

add_event_handler('get_admin_plugin_menu_links', 'pp_piwigo_lrc_admin_menu_links');

function pp_piwigo_lrc_admin_menu_links($menu)
{
    // Adds a plugin admin page link for webmasters only.
    if (!function_exists('is_webmaster') || !is_webmaster()) {
        return $menu;
    }

    $menu[] = array(
        'NAME' => 'PiwigoPublish LRC Companion',
        'URL' => get_admin_plugin_menu_link(PP_PIWIGO_LRC_PATH . 'admin.php'),
    );

    return $menu;
}
