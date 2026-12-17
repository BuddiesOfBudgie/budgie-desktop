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
	 * InitSystem for systemd, placing apps and commands in transient units of the user manager.
	 */
	public class SystemdInit : Object, InitSystem {
		private const int EXPAND_ENVIRONMENT_VERSION = 254; // first systemd-run with --expand-environment

		/**
		 * Move a launched app's process into its own transient scope under app.slice, so systemd
		 * accounts for it apart from the session and systemd-oomd can kill it on its own.
		 */
		public void adopt_app(AppInfo info, int32 pid) {
			move_to_scope.begin(scope_name(info, pid), info.get_display_name(), pid); // async, the launch does not wait on systemd
		}

		/**
		 * Wrap argv in systemd-run, running it as a transient user service with the session's
		 * environment, attached to this terminal so it keeps input, signals and exit status.
		 *
		 * The service manager expands ${VAR} in the command's arguments, which a command
		 * already parsed like a shell should not get. systemd-run 254 and later turn that off
		 * with --expand-environment=no; older ones get each "$" escaped as "$$" instead.
		 *
		 * systemd-run: https://www.freedesktop.org/software/systemd/man/latest/systemd-run.html
		 */
		public string[] wrap_command(string[] argv) {
			if (Environment.find_program_in_path("systemd-run") == null) { // without it, run the command as is
				return argv;
			}

			string[] run_argv = {
				"systemd-run",
				"--user", // the calling user's service manager, which holds the session environment
				"--pty", // attach to this terminal so the command can be interactive
				"--pipe", // systemd-run picks --pipe instead when stdio is not a terminal
				"--quiet", // drop the "press ^] three times" banner and the runtime summary
				"--same-dir", // run in this directory, not $HOME
				"--collect", // unload the unit when the command fails too, systemd keeps failed units until reset-failed
				"--unit=" + service_name(argv[0]), // app-budgie-<executable>@<random>.service, see service_name
			};

			bool can_disable_expansion = get_systemd_run_version() >= EXPAND_ENVIRONMENT_VERSION;
			if (can_disable_expansion) {
				run_argv += "--expand-environment=no"; // keep ${VAR} literal as a shell-parsed command expects
			}

			run_argv += "--"; // the command follows, so its options are not systemd-run's

			foreach (unowned string arg in argv) {
				run_argv += can_disable_expansion ? arg : arg.replace("$", "$$"); // "$$" expands back to a literal "$"
			}

			return run_argv;
		}

		/**
		 * The major version of the systemd-run on PATH, or 0 if it cannot be read.
		 */
		private static int get_systemd_run_version() {
			string output;

			try {
				Process.spawn_sync(
					null,
					{ "systemd-run", "--version" },
					null,
					SpawnFlags.SEARCH_PATH | SpawnFlags.STDERR_TO_DEV_NULL,
					null,
					out output,
					null,
					null
				);
			} catch (SpawnError e) {
				warning("SystemdInit: unable to read the systemd-run version: %s", e.message);
				return 0;
			}

			string[] fields = output.split(" ", 3); // the first line reads e.g. "systemd 262 (262.2-1.fc45)"
			if (fields.length < 2) {
				return 0;
			}

			return int.parse(fields[1]);
		}

		/**
		 * The service unit name for a command, app-budgie-<executable>@<random>.service,
		 * per systemd's desktop environment integration naming.
		 *
		 * Naming: https://systemd.io/DESKTOP_ENVIRONMENTS/
		 */
		private static string service_name(string executable) {
			string random = Uuid.string_random().replace("-", ""); // instance names must be unique per run
			return "app-budgie-%s@%s.service".printf(escape_app_id(Path.get_basename(executable)), random);
		}

		/**
		 * The scope unit name for a launched process, app-budgie-<ApplicationID>-<pid>.scope,
		 * per systemd's desktop environment integration naming.
		 *
		 * Naming: https://systemd.io/DESKTOP_ENVIRONMENTS/
		 */
		private static string scope_name(AppInfo info, int32 pid) {
			string? app_id = info.get_id();
			var desktop_info = info as DesktopAppInfo;
			if (app_id == null && desktop_info != null && desktop_info.get_filename() != null) { // desktop file loaded by path has no ID
				app_id = Path.get_basename(desktop_info.get_filename());
			}

			if (app_id == null) { // command line launches have no desktop file
				app_id = Path.get_basename(info.get_executable());
			}

			// if the app_id has a .desktop at the end, slice it off since the spec wants a bare app id
			// we're using a substring instead of .replace since we don't want to risk messing up any rev-dns app names that may
			// contain .desktop in it
			if (app_id.has_suffix(".desktop")) {
				app_id = app_id.substring(0, app_id.length - ".desktop".length);
			}

			return "app-budgie-%s-%d.scope".printf(escape_app_id(app_id), pid);
		}

		/**
		 * Escape an application ID for use in a unit name.
		 */
		private static string escape_app_id(string app_id) {
			// Unit names only allow ASCII alphanumerics and ":_.", and "-" separates the
			// name's parts, so escape everything else as \xNN like systemd-escape does
			var escaped = new StringBuilder();
			foreach (uint8 byte in app_id.data) { // bytes, so multibyte UTF-8 escapes per byte like systemd-escape
				char c = (char) byte;
				if (c.isalnum() || c == ':' || c == '_' || c == '.') {
					escaped.append_c(c);
				} else {
					escaped.append_printf("\\x%02x", byte); // e.g. "-" becomes "\x2d"
				}
			}

			return escaped.str;
		}

		/**
		 * Ask the systemd user manager to start a transient scope holding pid.
		 *
		 * StartTransientUnit: https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.systemd1.html
		 * Properties: https://systemd.io/TRANSIENT-SETTINGS/
		 */
		private static async void move_to_scope(string unit, string description, int32 pid) {
			Variant[] properties = {
				new Variant("(sv)", "PIDs", new Variant.array(VariantType.UINT32, { new Variant.uint32((uint32) pid) })), // move the running process in
				new Variant("(sv)", "Slice", new Variant.string("app.slice")), // the slice systemd-oomd watches for user apps
				new Variant("(sv)", "Description", new Variant.string(description)), // shown by systemctl --user
				new Variant("(sv)", "CollectMode", new Variant.string("inactive-or-failed")), // unload the unit even if the app crashes
			};

			// StartTransientUnit(name, mode, properties, auxiliary units)
			var parameters = new Variant.tuple({
				new Variant.string(unit),
				new Variant.string("fail"), // error out rather than replace a unit with the same name
				new Variant.array(new VariantType("(sv)"), properties),
				new Variant.array(new VariantType("(sa(sv))"), {}),
			});

			try {
				var bus = yield Bus.get(BusType.SESSION);
				yield bus.call(
					"org.freedesktop.systemd1",
					"/org/freedesktop/systemd1",
					"org.freedesktop.systemd1.Manager",
					"StartTransientUnit",
					parameters,
					new VariantType("(o)"),
					DBusCallFlags.NONE,
					-1
				);
			} catch (Error e) {
				warning("SystemdInit: failed to start %s: %s", unit, e.message);
			}
		}
	}
}
