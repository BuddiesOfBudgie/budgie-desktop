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
	public const string LAUNCHER_DBUS_NAME = "org.buddiesofbudgie.Launcher";
	public const string LAUNCHER_DBUS_PATH = "/org/buddiesofbudgie/Launcher";

	/**
	 * Load a desktop entry from an absolute path, or look it up by ID with or without the .desktop suffix.
	 */
	public DesktopAppInfo? desktop_app_info_for(string desktop) {
		if (Path.is_absolute(desktop)) {
			return new DesktopAppInfo.from_filename(desktop);
		}

		string id = desktop.has_suffix(".desktop") ? desktop : desktop + ".desktop";
		return new DesktopAppInfo(id);
	}

	/**
	 * Errors the launcher service returns over D-Bus.
	 */
	[DBus (name = "org.buddiesofbudgie.Launcher.Error")]
	public errordomain LauncherError {
		NOT_FOUND,
		FAILED,
	}

	/**
	 * Client side of the launcher service budgie-daemon exposes on the session bus.
	 *
	 * platform_data may carry an "activation-token" string for the launched app, and for
	 * launch_command a "working-directory" absolute path to run the command line in.
	 */
	[DBus (name = "org.buddiesofbudgie.Launcher")]
	public interface LauncherDBus : Object {
		public abstract void launch_desktop(string desktop, string[] uris, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError;
		public abstract void launch_action(string desktop, string action, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError;
		public abstract void launch_default_for_uri_scheme(string scheme, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError;
		public abstract void launch_default_for_type(string content_type, string[] uris, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError;
		public abstract void launch_uris(string[] uris, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError;
		public abstract void launch_command(string command_line, HashTable<string, Variant> platform_data) throws DBusError, IOError, LauncherError;
	}
}
