<?php
/**
 * Plugin Name: Mirror Sync (demo stub)
 * Description: Minimal stand-in plugin used to demonstrate the CI/CD pipeline. Replace with your own plugin.
 * Version: 0.1.0
 * Author: Your Name
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

add_action(
	'wp_footer',
	function () {
		echo '<!-- mirror-sync 0.1.0 -->';
	}
);
