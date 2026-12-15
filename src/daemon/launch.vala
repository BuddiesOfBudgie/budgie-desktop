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

/**
* budgie-launch
*
* Runs a command line in this terminal, or asks budgie-daemon's launcher service to
* launch a command line, an application by desktop ID or file, or the default
* application for a URI scheme or content type, in the running graphical session.
*/

namespace Budgie {
	public class Launcher {
		private static string? desktop = null;
		private static string? action = null;
		private static string? uri_scheme = null;
		private static string? content_type = null;
		private static string? command = null;
		private static bool detach = false;

		private const OptionEntry[] OPTIONS = {
			{ "command", 'c', OptionFlags.NONE, OptionArg.STRING, ref command,
			N_("Run this command line, e.g. \"kwrite notes.txt\""), N_("COMMAND") },
			{ "detach", 0, OptionFlags.NONE, OptionArg.NONE, ref detach,
			N_("With --command, launch it in the session and return instead of running it in this terminal"), null },
			{ "desktop", 'd', OptionFlags.NONE, OptionArg.STRING, ref desktop,
			N_("Launch the application with this desktop ID or .desktop file path"), N_("DESKTOP") },
			{ "action", 'a', OptionFlags.NONE, OptionArg.STRING, ref action,
			N_("With --desktop, launch this action from its desktop file, e.g. NewWindow"), N_("ACTION") },
			{ "uri-scheme", 'u', OptionFlags.NONE, OptionArg.STRING, ref uri_scheme,
			N_("Launch the default application for this URI scheme, e.g. https"), N_("SCHEME") },
			{ "content-type", 't', OptionFlags.NONE, OptionArg.STRING, ref content_type,
			N_("Launch the default application for this content type, e.g. audio/mpeg"), N_("TYPE") },
			{ null }
		};

		/**
		 * Ask budgie-daemon's launcher service for whichever launch the options name.
		 */
		private static void request_launch() throws Error {
			LauncherDBus launcher = Bus.get_proxy_sync(BusType.SESSION, LAUNCHER_DBUS_NAME, LAUNCHER_DBUS_PATH);
			var platform_data = new HashTable<string, Variant>(str_hash, str_equal);

			if (command != null) {
				launcher.launch_command(command, platform_data);
				return;
			}

			if (desktop != null && action != null) {
				launcher.launch_action(desktop, action, platform_data);
				return;
			}

			if (desktop != null) {
				launcher.launch_desktop(desktop, {}, platform_data);
				return;
			}

			if (uri_scheme != null) {
				launcher.launch_default_for_uri_scheme(uri_scheme, platform_data);
				return;
			}

			launcher.launch_default_for_type(content_type, {}, platform_data);
		}

		/**
		 * Fill in variables this process lacks, e.g. WAYLAND_DISPLAY over SSH, from the
		 * graphical session's environment held by the systemd user manager.
		 */
		private static void import_session_environment() {
			Variant? session_env = null;

			try {
				var manager = new DBusProxy.for_bus_sync(
					BusType.SESSION,
					DBusProxyFlags.DO_NOT_CONNECT_SIGNALS,
					null,
					"org.freedesktop.systemd1",
					"/org/freedesktop/systemd1",
					"org.freedesktop.systemd1.Manager"
				);
				session_env = manager.get_cached_property("Environment");
			} catch (Error e) {
				warning("Unable to read the session environment: %s", e.message);
				return;
			}

			if (session_env == null) {
				return;
			}

			foreach (string entry in session_env.get_strv()) {
				int separator = entry.index_of_char('=');
				if (separator <= 0) {
					continue;
				}

				Environment.set_variable(entry.substring(0, separator), entry.substring(separator + 1), false);
			}
		}

		/**
		 * Replace this process with the command so it keeps the terminal, signals and exit status.
		 */
		private static int exec_command(string command_line) {
			string[] argv;

			try {
				Shell.parse_argv(command_line, out argv);
			} catch (ShellError e) {
				printerr(_("Error: %s\n"), e.message);
				return 1;
			}

			Posix.execvp(argv[0], argv);
			printerr(_("Error: Failed to run %s: %s\n"), argv[0], Posix.strerror(Posix.errno));
			return 1;
		}

		public static int main(string[] args) {
			Intl.setlocale(LocaleCategory.ALL, "");
			Intl.bindtextdomain(Budgie.GETTEXT_PACKAGE, Budgie.LOCALEDIR);
			Intl.bind_textdomain_codeset(Budgie.GETTEXT_PACKAGE, "UTF-8");
			Intl.textdomain(Budgie.GETTEXT_PACKAGE);

			try {
				var context = new OptionContext(null);
				context.add_main_entries(OPTIONS, Budgie.GETTEXT_PACKAGE);
				context.parse(ref args);
			} catch (OptionError e) {
				printerr(_("Error: %s\n"), e.message);
				return 1;
			}

			int given = 0;
			if (desktop != null) given++;
			if (uri_scheme != null) given++;
			if (content_type != null) given++;
			if (command != null) given++;

			if (given != 1) {
				printerr(_("Error: Must specify exactly one of --command, --desktop, --uri-scheme or --content-type\n"));
				printerr(_("Run with --help for usage information\n"));
				return 1;
			}

			if (action != null && desktop == null) {
				printerr(_("Error: --action only applies to --desktop\n"));
				return 1;
			}

			if (detach && command == null) {
				printerr(_("Error: --detach only applies to --command\n"));
				return 1;
			}

			if (command != null && !detach) {
				import_session_environment();
				return exec_command(command);
			}

			try {
				request_launch();
			} catch (Error e) {
				DBusError.strip_remote_error(e);
				printerr(_("Error: %s\n"), e.message);
				return 1;
			}

			return 0;
		}
	}
}
