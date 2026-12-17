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
	* Represents an action declared by an application's desktop file,
	* such as "New Window".
	*/
	public class ApplicationAction : Object {
		public string id { get; construct; }
		public string name { get; construct; }

		public ApplicationAction(string id, string name) {
			Object(id: id, name: name);
		}
	}

	/**
	* Represents an application that can be ran.
	*/
	public class Application : Object {
		public string name { get; construct set; }
		public string description { get; private set; default = ""; }
		public string desktop_id { get; construct set; }
		public string exec { get; private set; }
		public string[] keywords { get; private set;}
		public Icon icon { get; private set; default = new ThemedIcon.with_default_fallbacks("application-default-icon"); }
		public string desktop_path { get; private set; }
		public string categories { get; private set; }
		public string[] content_types { get; private set; }
		public string generic_name { get; private set; default = ""; }
		public bool prefers_default_gpu { get; private set; default = false; }
		public bool should_show { get; private set; default = true; }
		public bool dbus_activatable { get; private set; default = false; }

		// An object array can't be a GObject property, so this is read
		// through get_actions()
		private ApplicationAction[] actions;

		private DesktopAppInfo app_info;

		/**
		* Emitted when the application is launched.
		*
		* See https://valadoc.org/gio-2.0/GLib.AppLaunchContext.launched.html
		*/
		public signal void launched(AppInfo info, Variant platform_data);

		/**
		* Emitted when the application fails to launch.
		*
		* See https://valadoc.org/gio-2.0/GLib.AppLaunchContext.launch_failed.html
		*/
		public signal void launch_failed(string startup_notify_id);

		private Switcheroo switcheroo;

		/**
		* Create a new application from a `DesktopAppInfo`.
		*/
		public Application(DesktopAppInfo app_info) {
			this.app_info = app_info;
			this.name = app_info.get_display_name();
			this.description = app_info.get_description() ?? name;
			this.exec = app_info.get_commandline();
			this.desktop_id = app_info.get_id();
			this.desktop_path = app_info.get_filename();
			this.keywords = app_info.get_keywords();
			this.categories = app_info.get_categories();
			this.content_types = app_info.get_supported_types();
			this.generic_name = app_info.get_generic_name();
			this.prefers_default_gpu = !app_info.get_boolean("PrefersNonDefaultGPU");
			this.should_show = app_info.should_show();
			this.dbus_activatable = app_info.get_boolean("DBusActivatable");
			this.actions = parse_actions(app_info);

			// Try to get an icon from the desktop file
			var desktop_icon = app_info.get_icon();
			if (desktop_icon != null) {
				// Make sure we have a usable icon
				unowned var theme = Gtk.IconTheme.get_default();
				if (theme.lookup_by_gicon(desktop_icon, 64, Gtk.IconLookupFlags.USE_BUILTIN) != null) {
					this.icon = desktop_icon;
				}
			}
		}

		construct {
			this.switcheroo = new Switcheroo();
		}

		/**
		* The actions this application's desktop file declares.
		*/
		public unowned ApplicationAction[] get_actions() {
			return this.actions;
		}

		/**
		* Read the desktop file's actions and their display names.
		*
		* Actions without a name are dropped, as there is nothing to label
		* them with.
		*/
		private static ApplicationAction[] parse_actions(DesktopAppInfo app_info) {
			ApplicationAction[] parsed = {};

			foreach (unowned var action in app_info.list_actions()) {
				if (action.length == 0) {
					continue;
				}

				var action_name = app_info.get_action_name(action);
				if (action_name == null || action_name.length == 0) {
					continue;
				}

				parsed += new ApplicationAction(action, action_name);
			}

			return parsed;
		}

		/**
		* Create a launch context carrying the activation token and this application's GPU profile.
		*/
		public AppLaunchContext create_launch_context(string? activation_token = null) {
			var context = new LaunchContext(activation_token);

			// Hook up our signals for rebroadcast
			context.launched.connect((info, data) => {
				this.launched(info, data);
			});
			context.launch_failed.connect((startup_id) => {
				this.launch_failed(startup_id);
			});

			// Try to apply a GPU profile if necessary for multiple GPU setups
			switcheroo.apply_gpu_profile(context, this.prefers_default_gpu);

			return context;
		}

		/**
		* Launch this application through budgie-daemon's launcher service.
		*
		* Returns `true` if the service launched it, otherwise `false`.
		*/
		public bool launch() {
			return LauncherClient.launch_desktop(this.desktop_path ?? this.desktop_id); // the path also finds desktop files outside the data dirs
		}

		/**
		* Launch this application in this process, opening uris with it.
		*
		* Returns `true` if the application launched successfully,
		* otherwise `false`.
		*/
		public bool launch_with_context(AppLaunchContext context, string[] uris = {}) {
			try {
				var cmd = this.app_info.get_commandline();

				string[] parsed_args;
				GLib.Shell.parse_argv(cmd, out parsed_args);

				if (parsed_args.length == 0 || parsed_args[0] != "pkexec") {
					var uri_list = new List<string>();
					foreach (unowned string uri in uris) {
						uri_list.append(uri);
					}

					this.app_info.launch_uris(uri_list, context);
					return true;
				}

				// We need special handling of pkexec based elevation under
				// wayland - pkexec strips the users environment which includes
				// wayland environment stuff. To overcome this we need to include
				// the wayland environment vars as part of the command to be executed

				// Scan for pkexec options denoted by a -
				int pkexec_options = 1;
				while (pkexec_options < parsed_args.length && parsed_args[pkexec_options].has_prefix("-")) {
					pkexec_options++;
				}

				// Gather Wayland info from the *user* environment
				var wayland_display = GLib.Environment.get_variable("WAYLAND_DISPLAY"); // e.g. "wayland-0"
				var xdg_runtime_dir = GLib.Environment.get_variable("XDG_RUNTIME_DIR"); // e.g. "/run/user/1000"

				// Build argv
				string[] argv = {"pkexec"};

				// Append pkexec options (parsed_args[1..i-1])
				for (int pkexec_args = 1; pkexec_args < pkexec_options; pkexec_args++) {
					argv += parsed_args[pkexec_args];
				}

				// Append the wayland vars
				argv += "env";
				if (wayland_display != null && wayland_display.length > 0) {
					argv += "WAYLAND_DISPLAY=%s".printf(wayland_display);
				}

				if (xdg_runtime_dir != null && xdg_runtime_dir.length > 0) {
					argv += "XDG_RUNTIME_DIR=%s".printf(xdg_runtime_dir);
				}

				var budgie_context = context as LaunchContext;
				if (budgie_context != null && budgie_context.activation_token != null) { // pkexec strips it from the environment too, so the window can take focus
					argv += "XDG_ACTIVATION_TOKEN=%s".printf(budgie_context.activation_token);
				}

				// Append original executable + its arguments, with field codes expanded
				for (int orig = pkexec_options; orig < parsed_args.length; orig++) {
					foreach (unowned string arg in expand_field_code(parsed_args[orig], uris)) {
						argv += arg;
					}
				}

				// spawn asyncronously the re-made commandline
				string[] envv = context.get_environment();
				Pid child_pid;

				GLib.Process.spawn_async(
					"/",
					argv,
					envv,
					GLib.SpawnFlags.SEARCH_PATH | GLib.SpawnFlags.DO_NOT_REAP_CHILD,
					null,
					out child_pid
				);

				GLib.ChildWatch.add(child_pid, (pid, status) => {
					GLib.Process.close_pid(pid);
				});

				return true;

			} catch (Error e) {
				warning("Failed to launch application '%s': %s", name, e.message);
				return false;
			}
		}

		/**
		* The arguments an Exec argument expands to, for the pkexec path that spawns without GIO.
		*
		* %f and %u take the first of uris, %F and %U all of them, and the other field codes
		* are dropped. Field codes: https://specifications.freedesktop.org/desktop-entry-spec/latest/exec-variables.html
		*/
		private static string[] expand_field_code(string arg, string[] uris) {
			switch (arg) {
				case "%u":
					return uris.length > 0 ? new string[] { uris[0] } : new string[] {};
				case "%U":
					return uris;
				case "%f":
					return uris.length > 0 ? new string[] { uri_to_path(uris[0]) } : new string[] {};
				case "%F":
					string[] paths = {};
					foreach (unowned string uri in uris) {
						paths += uri_to_path(uri);
					}

					return paths;
				default:
					break;
			}

			if (arg.length == 2 && arg[0] == '%' && arg[1] != '%') { // %i, %c, %k and deprecated codes carry nothing pkexec can pass on
				return {};
			}

			return { arg.replace("%%", "%") }; // "%%" is an escaped literal "%"
		}

		/**
		* The local path for a file URI, or the URI itself when it has no local path.
		*/
		private static string uri_to_path(string uri) {
			return File.new_for_uri(uri).get_path() ?? uri;
		}

		/**
		* Launch this application with the given action through budgie-daemon's launcher service.
		*/
		public void launch_action(string action) {
			LauncherClient.launch_action(this.desktop_path ?? this.desktop_id, action); // the path also finds desktop files outside the data dirs
		}

		/**
		* Launch this application with the given action and launch context, in this process.
		*/
		public void launch_action_with_context(string action, AppLaunchContext context) {
			this.app_info.launch_action(action, context);
		}
	}
}
