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
	 * InitSystem for init systems Budgie has no integration with.
	 */
	public class NoopInit : Object, InitSystem {
		/**
		 * Leave the app where it was launched.
		 */
		public void adopt_app(AppInfo info, int32 pid) {}

		/**
		 * Run argv as is.
		 */
		public string[] wrap_command(string[] argv) {
			return argv;
		}
	}
}
