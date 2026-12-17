/*
 * This file is part of budgie-desktop
 *
 * Copyright Budgie Desktop Developers
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 */

namespace Budgie {
	/**
	 * Requests launches from budgie-daemon's launcher service, so every launch on the
	 * desktop gets the same launch context, GPU profile and pkexec handling.
	 */
	public class LauncherClient : Object {
		private static LauncherDBus? proxy = null;

		/**
		 * The launcher service proxy, connected on first use.
		 */
		private static LauncherDBus get_proxy() throws IOError {
			if (proxy == null) { // connect once and reuse it for every launch
				proxy = Bus.get_proxy_sync<LauncherDBus>(BusType.SESSION, LAUNCHER_DBUS_NAME, LAUNCHER_DBUS_PATH);
			}

			return proxy;
		}

		/**
		 * Platform data carrying an activation token for info, so the launched window can take focus.
		 */
		private static HashTable<string, Variant> platform_data(AppInfo? info) {
			var data = new HashTable<string, Variant>(str_hash, str_equal);
			if (info == null) { // the service still launches, just without focus handoff
				return data;
			}

			var display = Gdk.Display.get_default();
			if (display == null) { // no display to request a token from
				return data;
			}

			string? token = display.get_app_launch_context().get_startup_notify_id(info, null); // requests an xdg-activation token from the compositor
			if (token != null) {
				data.insert("activation-token", token);
			}

			return data;
		}

		/**
		 * Launch the application with this desktop ID or .desktop file path, opening uris with it.
		 */
		public static bool launch_desktop(string desktop, string[] uris = {}) {
			try {
				get_proxy().launch_desktop(desktop, uris, platform_data(desktop_app_info_for(desktop)));
				return true;
			} catch (Error e) {
				warning("Unable to launch %s: %s", desktop, e.message);
				return false;
			}
		}

		/**
		 * Launch one of the actions an application's desktop file declares.
		 */
		public static bool launch_action(string desktop, string action) {
			try {
				get_proxy().launch_action(desktop, action, platform_data(desktop_app_info_for(desktop)));
				return true;
			} catch (Error e) {
				warning("Unable to launch action %s of %s: %s", action, desktop, e.message);
				return false;
			}
		}

		/**
		 * Launch the default application for a URI scheme, e.g. https.
		 */
		public static bool launch_default_for_uri_scheme(string scheme) {
			try {
				get_proxy().launch_default_for_uri_scheme(scheme, platform_data(AppInfo.get_default_for_uri_scheme(scheme)));
				return true;
			} catch (Error e) {
				warning("Unable to launch the default application for %s: %s", scheme, e.message);
				return false;
			}
		}

		/**
		 * Launch the default application for a content type, opening uris with it.
		 */
		public static bool launch_default_for_type(string content_type, string[] uris = {}) {
			AppInfo? info = AppInfo.get_default_for_type(content_type, uris.length > 0); // resolve the app here too, for its activation token

			try {
				get_proxy().launch_default_for_type(content_type, uris, platform_data(info));
				return true;
			} catch (Error e) {
				warning("Unable to launch the default application for %s: %s", content_type, e.message);
				return false;
			}
		}

		/**
		 * Open uris with the default handler of the first one.
		 */
		public static bool launch_uris(string[] uris) {
			AppInfo? info = null;
			if (uris.length > 0) {
				try {
					info = File.new_for_uri(uris[0]).query_default_handler(); // resolve the handler here too, for its activation token
				} catch (Error e) {
					debug("No default handler for %s: %s", uris[0], e.message); // the service reports the missing handler
				}
			}

			try {
				get_proxy().launch_uris(uris, platform_data(info));
				return true;
			} catch (Error e) {
				warning("Unable to open %s: %s", string.joinv(" ", uris), e.message);
				return false;
			}
		}

		/**
		 * Run a command line in the session, detached from the caller.
		 */
		public static bool launch_command(string command_line) {
			AppInfo? info = null;
			try {
				info = AppInfo.create_from_commandline(command_line, null, AppInfoCreateFlags.NONE); // an AppInfo to request the activation token for
			} catch (Error e) {
				warning("Unable to run %s: %s", command_line, e.message);
				return false;
			}

			try {
				get_proxy().launch_command(command_line, platform_data(info));
				return true;
			} catch (Error e) {
				warning("Unable to run %s: %s", command_line, e.message);
				return false;
			}
		}
	}
}
