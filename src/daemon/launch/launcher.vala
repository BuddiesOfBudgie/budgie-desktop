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
	 * same launch context, GPU profile, pkexec handling and init system adoption, with the
	 * session's environment.
	 */
	[DBus (name = "org.buddiesofbudgie.Launcher")]
	public class LauncherService : Object {
		construct {
			new Switcheroo(); // its static construct connects to switcheroo-control asynchronously, so start it before the first launch needs it
		}

		/**
		 * Own the launcher service name on the session bus.
		 */
		[DBus (visible = false)]
		public void setup_dbus(bool replace) {
			var flags = BusNameOwnerFlags.ALLOW_REPLACEMENT; // let a daemon started with --replace take over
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
			if (!(action in info.list_actions())) { // fail with NOT_FOUND before GIO tries to launch it
				throw new LauncherError.NOT_FOUND(_("%s has no action %s"), desktop, action);
			}

			var app = new Application(info);
			var context = app.create_launch_context(activation_token(platform_data));
			context.launched.connect(on_launched); // adopt the process once GIO spawns it
			app.launch_action_with_context(action, context);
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
			AppInfo? info = AppInfo.get_default_for_type(content_type, uris.length > 0); // only require URI support when there are URIs to open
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
				info = File.new_for_uri(uris[0]).query_default_handler(); // the first URI picks the handler for all of them
			} catch (Error e) {
				throw new LauncherError.NOT_FOUND(_("No default handler for %s: %s"), uris[0], e.message);
			}

			launch_app(info, uris, activation_token(platform_data));
		}

		/**
		 * Run a command line in the session, in the client's working directory if it sent one.
		 *
		 * The command line runs through an in-memory desktop entry, whose Exec key GIO splits
		 * like a shell and whose Path key sets the working directory.
		 */
		public void launch_command(string command_line, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError {
			string[] argv;
			try {
				Shell.parse_argv(command_line, out argv); // only to name the entry after its executable
			} catch (ShellError e) {
				throw new LauncherError.FAILED(_("Failed to run %s: %s"), command_line, e.message);
			}

			// Desktop entry keys: https://specifications.freedesktop.org/desktop-entry-spec/latest/recognized-keys.html
			var entry = new KeyFile();
			entry.set_string(KeyFileDesktop.GROUP, KeyFileDesktop.KEY_TYPE, KeyFileDesktop.TYPE_APPLICATION);
			entry.set_string(KeyFileDesktop.GROUP, KeyFileDesktop.KEY_NAME, Path.get_basename(argv[0])); // shown as the scope's description
			entry.set_string(KeyFileDesktop.GROUP, KeyFileDesktop.KEY_EXEC, command_line.replace("%", "%%")); // Exec reads %x as a field code, so keep every % literal

			string? working_directory = platform_string(platform_data, "working-directory");
			if (working_directory != null && Path.is_absolute(working_directory)) { // relative paths in the command resolve against it, not the daemon's
				entry.set_string(KeyFileDesktop.GROUP, KeyFileDesktop.KEY_PATH, working_directory);
			}

			var info = new DesktopAppInfo.from_keyfile(entry);
			if (info == null) { // GIO rejected the entry, e.g. an Exec it cannot parse
				throw new LauncherError.FAILED(_("Failed to run %s"), command_line);
			}

			var context = new LaunchContext(activation_token(platform_data)); // no Budgie.Application, a command line has no GPU preference
			context.launched.connect(on_launched); // adopt the process once GIO spawns it

			try {
				info.launch(null, context);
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
			if (desktop_info == null) { // Budgie.Application needs a desktop entry
				throw new LauncherError.NOT_FOUND(_("%s has no desktop entry"), info.get_name());
			}

			var app = new Application(desktop_info);
			var context = app.create_launch_context(activation_token);
			context.launched.connect(on_launched); // adopt the process once GIO spawns it
			if (!app.launch_with_context(context, uris)) {
				throw new LauncherError.FAILED(_("Failed to launch %s"), app.name);
			}
		}

		/**
		 * Hand a launched app's process over to the init system.
		 */
		private static void on_launched(AppLaunchContext context, AppInfo info, Variant platform_data) {
			int32 pid = 0;
			if (!platform_data.lookup("pid", "i", out pid) || pid <= 0) { // D-Bus activated apps report no pid
				return;
			}

			Init.get_default().adopt_app(info, pid);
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
			return platform_string(platform_data, "activation-token");
		}

		/**
		 * A string value the client sent in platform_data, or null if it is missing or not a string.
		 */
		private static string? platform_string(HashTable<string, Variant> platform_data, string key) {
			Variant? value = platform_data.lookup(key);
			if (value == null || !value.is_of_type(VariantType.STRING)) { // ignore a malformed value from the client
				return null;
			}

			return value.get_string();
		}
	}
}
