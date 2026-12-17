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
	 * Detects the init system once per process and hands out its InitSystem.
	 */
	public class Init : Object {
		private static InitSystem? instance = null;

		/**
		 * The InitSystem for the init system this process runs under.
		 */
		public static InitSystem get_default() {
			if (instance != null) {
				return instance;
			}

			// the same check as sd_booted(3), see https://www.freedesktop.org/software/systemd/man/latest/sd_booted.html
			if (FileUtils.test("/run/systemd/system", FileTest.IS_DIR)) {
				instance = new SystemdInit();
			} else {
				instance = new NoopInit();
			}

			return instance;
		}
	}
}
