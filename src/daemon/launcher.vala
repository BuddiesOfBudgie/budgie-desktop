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
	 * Launches applications for the whole desktop over D-Bus, so every launch gets the
	 * same launch context, GPU profile and pkexec handling, with the session's environment.
	 */
	[DBus (name = "org.buddiesofbudgie.Launcher")]
	public class LauncherService : Object {
		/**
		 * Own the launcher service name on the session bus.
		 */
		[DBus (visible = false)]
		public void setup_dbus(bool replace) {
			var flags = BusNameOwnerFlags.ALLOW_REPLACEMENT;
			if (replace) {
				flags |= BusNameOwnerFlags.REPLACE;
			}

			Bus.own_name(BusType.SESSION, LAUNCHER_DBUS_NAME, flags,
				on_bus_acquired,
				on_name_acquired,
				Budgie.DaemonNameLost);
		}

		/**
		 * Export the service once the bus connection is available.
		 */
		private void on_bus_acquired(DBusConnection conn) {
			try {
				conn.register_object(LAUNCHER_DBUS_PATH, this);
			} catch (Error e) {
				critical("LauncherService: failed to register: %s", e.message);
			}
		}

		/**
		 * Log that the service name is ours.
		 */
		private void on_name_acquired(DBusConnection conn, string name) {
			debug("LauncherService: acquired %s", name);
		}

		/**
		 * Launch the application with this desktop ID or .desktop file path, opening uris with it.
		 */
		public void launch_desktop(string desktop, string[] uris, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError {
			launch_app(find_desktop(desktop), uris, activation_token(platform_data));
		}

		/**
		 * Launch one of the actions an application's desktop file declares.
		 */
		public void launch_action(string desktop, string action, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError {
			var info = find_desktop(desktop);
			if (!(action in info.list_actions())) {
				throw new LauncherError.NOT_FOUND(_("%s has no action %s"), desktop, action);
			}

			var app = new Application(info);
			app.launch_action_with_context(action, app.create_launch_context(activation_token(platform_data)));
		}

		/**
		 * Launch the default application for a URI scheme, e.g. https.
		 */
		public void launch_default_for_uri_scheme(string scheme, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError {
			AppInfo? info = AppInfo.get_default_for_uri_scheme(scheme);
			if (info == null) {
				throw new LauncherError.NOT_FOUND(_("No default application for %s"), scheme);
			}

			launch_app(info, {}, activation_token(platform_data));
		}

		/**
		 * Launch the default application for a content type, opening uris with it.
		 */
		public void launch_default_for_type(string content_type, string[] uris, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError {
			AppInfo? info = AppInfo.get_default_for_type(content_type, uris.length > 0);
			if (info == null) {
				throw new LauncherError.NOT_FOUND(_("No default application for %s"), content_type);
			}

			launch_app(info, uris, activation_token(platform_data));
		}

		/**
		 * Open uris with the default handler of the first one.
		 */
		public void launch_uris(string[] uris, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError {
			if (uris.length == 0) {
				throw new LauncherError.FAILED(_("No URIs to open"));
			}

			AppInfo info;
			try {
				info = File.new_for_uri(uris[0]).query_default_handler();
			} catch (Error e) {
				throw new LauncherError.NOT_FOUND(_("No default handler for %s: %s"), uris[0], e.message);
			}

			launch_app(info, uris, activation_token(platform_data));
		}

		/**
		 * Run a command line in the session.
		 */
		public void launch_command(string command_line, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError {
			try {
				var info = AppInfo.create_from_commandline(command_line, null, AppInfoCreateFlags.NONE);
				info.launch(null, new LaunchContext(activation_token(platform_data)));
			} catch (Error e) {
				throw new LauncherError.FAILED(_("Failed to run %s: %s"), command_line, e.message);
			}
		}

		/**
		 * Launch an application as a Budgie.Application.
		 */
		[DBus (visible = false)]
		public static void launch_app(AppInfo info, string[] uris, string? activation_token) throws LauncherError {
			var desktop_info = info as DesktopAppInfo;
			if (desktop_info == null) {
				throw new LauncherError.NOT_FOUND(_("%s has no desktop entry"), info.get_name());
			}

			var app = new Application(desktop_info);
			if (!app.launch_with_context(app.create_launch_context(activation_token), uris)) {
				throw new LauncherError.FAILED(_("Failed to launch %s"), app.name);
			}
		}

		/**
		 * The desktop entry for a desktop ID or path, or NOT_FOUND.
		 */
		private static DesktopAppInfo find_desktop(string desktop) throws LauncherError {
			DesktopAppInfo? info = desktop_app_info_for(desktop);
			if (info == null) {
				throw new LauncherError.NOT_FOUND(_("No application found for %s"), desktop);
			}

			return info;
		}

		/**
		 * The client's activation token from platform_data, if it sent one.
		 */
		private static string? activation_token(HashTable<string, Variant> platform_data) {
			Variant? token = platform_data.lookup("activation-token");
			if (token == null || !token.is_of_type(VariantType.STRING)) {
				return null;
			}

			return token.get_string();
		}
	}
}
