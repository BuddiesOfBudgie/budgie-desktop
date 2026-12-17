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
	 * What Budgie asks of the init system the session runs under.
	 */
	public interface InitSystem : Object {
		/**
		 * Hand an already running app's process over to the init system.
		 */
		public abstract void adopt_app(AppInfo info, int32 pid);

		/**
		 * The argv to exec to run argv under the init system, attached to this terminal.
		 */
		public abstract string[] wrap_command(string[] argv);
	}
}
