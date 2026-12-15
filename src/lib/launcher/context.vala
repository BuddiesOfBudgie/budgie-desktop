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
	 * Launch context that hands the requesting client's activation token to the launched app.
	 *
	 * GIO passes the startup notify ID on as DESKTOP_STARTUP_ID and XDG_ACTIVATION_TOKEN,
	 * or in the platform data of D-Bus activated apps.
	 */
	public class LaunchContext : AppLaunchContext {
		public string? activation_token { get; construct; }

		public LaunchContext(string? activation_token) {
			Object(activation_token: activation_token);
		}

		/**
		 * The activation token this context was created with, for every app it launches.
		 */
		public override string? get_startup_notify_id(AppInfo info, List<File> files) {
			return activation_token;
		}
	}
}
