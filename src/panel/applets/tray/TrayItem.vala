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

const double TARGET_ICON_SCALE = 2.0 / 3.0;

[DBus (name="org.kde.StatusNotifierItem")]
internal interface SnItemProperties : Object {
	public abstract string category {owned get;}
	public abstract string id {owned get;}
	public abstract string title {owned get;}
	public abstract string status {owned get;}
	public abstract int32 window_id {get;}
	public abstract string icon_name {owned get;}
	[DBus (signature="a(iiay)")]
	public abstract Variant icon_pixmap {owned get;}
	public abstract string overlay_icon_name {owned get;}
	[DBus (signature="a(iiay)")]
	public abstract Variant overlay_icon_pixmap {owned get;}
	public abstract string attention_icon_name {owned get;}
	[DBus (signature="a(iiay)")]
	public abstract Variant attention_icon_pixmap {owned get;}
	public abstract string attention_movie_name {owned get;}
	public abstract string icon_theme_path {owned get;}
	[DBus (signature="(sa(iiay)ss)")]
	public abstract Variant? tool_tip {owned get;}
	public abstract bool item_is_menu {get;}
	public abstract ObjectPath? menu {owned get;}
}

[DBus (name="org.kde.StatusNotifierItem")]
internal interface SnItemInterface : Object {
	public abstract void context_menu(int x, int y) throws DBusError, IOError;
	public abstract void activate(int x, int y) throws DBusError, IOError;
	public abstract void secondary_activate(int x, int y) throws DBusError, IOError;
	public abstract void scroll(int delta, string orientation) throws DBusError, IOError;

	public abstract signal void new_title();
	public abstract signal void new_icon();
	public abstract signal void new_icon_theme_path(string new_path);
	public abstract signal void new_attention_icon();
	public abstract signal void new_overlay_icon();
	public abstract signal void new_tool_tip();
	public abstract signal void new_status(string new_status);
}

internal class TrayItem : Gtk.EventBox {
	private SnItemInterface dbus_item;
	private SnItemProperties dbus_properties;

	private string dbus_name;
	private string dbus_object_path;

	private DBusMenu context_menu;

	private Status status;

	private string? icon_theme_path = null;
	private Gtk.Image primary_icon;
	private Gtk.Image overlay_icon;

	public int target_icon_size = 8;

	public TrayItem(string dbus_name, string dbus_object_path, int applet_size) throws DBusError, IOError {
		this.dbus_item = Bus.get_proxy_sync(BusType.SESSION, dbus_name, dbus_object_path);
		this.dbus_properties = Bus.get_proxy_sync(BusType.SESSION, dbus_name, dbus_object_path);

		this.dbus_name = dbus_name;
		this.dbus_object_path = dbus_object_path;

		this.status = Status.from_string(dbus_properties.status);

		add_events(Gdk.EventMask.SCROLL_MASK);

		reset_icon_theme();

		primary_icon = new Gtk.Image();
		overlay_icon = new Gtk.Image();

		var overlay = new Gtk.Overlay();
		overlay.add(primary_icon);
		overlay.add_overlay(overlay_icon);

		resize(applet_size);
		add(overlay);

		reset_tooltip();

		if (dbus_properties.menu != null) {
			context_menu = new DBusMenu(dbus_name, dbus_properties.menu);
		}

		dbus_item.new_icon.connect(() => {
			update_dbus_properties();
			reset_icon();
		});
		dbus_item.new_attention_icon.connect(() => {
			update_dbus_properties();
			reset_icon();
		});
		dbus_item.new_icon_theme_path.connect((new_path) => {
			reset_icon_theme(new_path);
		});
		dbus_item.new_status.connect(update_status);
		dbus_item.new_tool_tip.connect(() => {
			update_dbus_properties();
			reset_tooltip();
		});

		show_all();
	}

	private void update_dbus_properties() {
		try {
			this.dbus_properties = Bus.get_proxy_sync(BusType.SESSION, dbus_name, dbus_object_path);
		} catch (Error e) {
			warning("Failed to update dbus properties: %s", e.message);
		}
	}

	private void update_status(string new_status) {
		update_dbus_properties();

		var old_status = this.status;
		this.status = Status.from_string(new_status);

		// Reset the icon in case the attention level changed
		if (old_status != this.status) {
			reset_icon();
		}
	}

	private void reset_icon() {
		SnIconPixmap[] icon_pixmaps = {};
		SnIconPixmap[] attention_icon_pixmaps = {};
		SnIconPixmap[] overlay_icon_pixmaps = {};

		if (dbus_properties.icon_pixmap != null) {
			icon_pixmaps = get_pixmap_from_variant(dbus_properties.icon_pixmap);
		}

		if (dbus_properties.attention_icon_pixmap != null) {
			attention_icon_pixmaps = get_pixmap_from_variant(dbus_properties.attention_icon_pixmap);
		}

		if (dbus_properties.overlay_icon_pixmap != null) {
			overlay_icon_pixmaps = get_pixmap_from_variant(dbus_properties.overlay_icon_pixmap);
		}

		if (this.status == Status.NEEDSATTENTION) {
			update_icon(primary_icon, dbus_properties.attention_icon_name, attention_icon_pixmaps, "application-default-icon");
		} else {
			update_icon(primary_icon, dbus_properties.icon_name, icon_pixmaps, "application-default-icon");
		}

		update_icon(overlay_icon, dbus_properties.overlay_icon_name, overlay_icon_pixmaps, null);

		if (target_icon_size > 0) {
			primary_icon.pixel_size = target_icon_size;
			overlay_icon.pixel_size = target_icon_size;
		}
	}

	private void update_icon(Gtk.Image icon, string? icon_name, SnIconPixmap[] icon_pixmaps, string? fallback_icon_name) {
		SnIconPixmap? icon_pixmap = null;
		foreach (SnIconPixmap pixmap in icon_pixmaps) {
			icon_pixmap = pixmap;
			if (icon_pixmap.width >= target_icon_size && icon_pixmap.height >= target_icon_size) {
				break;
			}
		}

		if (icon_name != null && icon_name.length > 0) {
			if (FileUtils.test(icon_name, FileTest.IS_REGULAR)) {
				// needed for noncompliant apps that use absolute paths for icon names
				try {
					var pixbuf = new Gdk.Pixbuf.from_file(icon_name);
					if (pixbuf != null) {
						pixbuf = pixbuf.scale_simple(target_icon_size, target_icon_size, Gdk.InterpType.BILINEAR);
						icon.set_from_pixbuf(pixbuf);
					}
				} catch (Error e) {
					warning("Failed to load icon file %s for tray icon: %s", icon_name, e.message);
					icon.set_from_icon_name(fallback_icon_name, Gtk.IconSize.LARGE_TOOLBAR);
				}
			} else if (icon_theme_path != null && !Gtk.IconTheme.get_default().has_icon(icon_name)) {
				var icon_theme = new Gtk.IconTheme();
				icon_theme.prepend_search_path(icon_theme_path);
				try {
					var pixbuf = icon_theme.load_icon(icon_name, target_icon_size, 0);
					if (pixbuf != null) {
						icon.set_from_pixbuf(pixbuf);
					} else {
						icon.set_from_icon_name(fallback_icon_name, Gtk.IconSize.LARGE_TOOLBAR);
					}
				} catch (Error e) {
					warning("Failed to fetch icon with name %s for tray icon: %s", icon_name, e.message);
					icon.set_from_icon_name(fallback_icon_name, Gtk.IconSize.LARGE_TOOLBAR);
				}
			} else {
				icon.set_from_icon_name(icon_name, Gtk.IconSize.LARGE_TOOLBAR);
			}

			icon.visible = true;
		} else if (icon_pixmap != null) {
			// ARGB32 to RGBA32
			var array = icon_pixmap.data.copy();
			for (var i = 0; i < icon_pixmap.data.length; i += 4) {
				array[i] = icon_pixmap.data[i + 1];
				array[i + 1] = icon_pixmap.data[i + 2];
				array[i + 2] = icon_pixmap.data[i + 3];
				array[i + 3] = icon_pixmap.data[i];
			}

			var pixbuf = new Gdk.Pixbuf.from_data(
				array,
				Gdk.Colorspace.RGB,
				true,
				8,
				icon_pixmap.width, icon_pixmap.height,
				Cairo.Format.ARGB32.stride_for_width(icon_pixmap.width)
			);
			pixbuf = pixbuf.scale_simple(target_icon_size, target_icon_size, Gdk.InterpType.BILINEAR);
			icon.set_from_pixbuf(pixbuf);
			icon.visible = true;
		} else if (fallback_icon_name != null) {
			icon.set_from_icon_name(fallback_icon_name, Gtk.IconSize.LARGE_TOOLBAR);
		} else {
			icon.visible = false;
		}
	}

	private void reset_icon_theme(string? new_path = null) {
		if (new_path != null) {
			icon_theme_path = new_path;
		} else if (dbus_properties.icon_theme_path != null) {
			icon_theme_path = dbus_properties.icon_theme_path;
		}
	}

	private void reset_tooltip() {
		if (dbus_properties.tool_tip == null) {
			set_tooltip_text(null);
			return;
		}

		var tooltip = get_tooltip_from_variant(dbus_properties.tool_tip);

		if (tooltip == null) {
			set_tooltip_text(null);
			return;
		}

		if (tooltip.markup != "") {
			set_tooltip_markup(tooltip.markup);
		} else {
			set_tooltip_text(tooltip.title);
		}
	}

	public override bool button_release_event(Gdk.EventButton event) {
		if (event.button == 2) { // Middle click
			secondary_activate(event);
			return Gdk.EVENT_STOP;
		} else if (event.button == 3 || dbus_properties.item_is_menu) { // Right click
			show_context_menu(event);
			return Gdk.EVENT_STOP;
		} else if (event.button == 1) { // Left click
			primary_activate(event);
			return Gdk.EVENT_STOP;
		}

		return base.button_release_event(event);
	}

	public override bool scroll_event(Gdk.EventScroll event) {
		switch (event.direction) {
			case Gdk.ScrollDirection.UP:
				send_scroll_event(1, "vertical");
				return Gdk.EVENT_STOP;
			case Gdk.ScrollDirection.DOWN:
				send_scroll_event(-1, "vertical");
				return Gdk.EVENT_STOP;
			case Gdk.ScrollDirection.LEFT:
				send_scroll_event(-1, "horizontal");
				return Gdk.EVENT_STOP;
			case Gdk.ScrollDirection.RIGHT:
				send_scroll_event(1, "horizontal");
				return Gdk.EVENT_STOP;
			default: {
				if (Math.fabs(event.delta_x) > 0.0) {
					send_scroll_event((int) Math.ceil(event.delta_x), "horizontal");
				}

				if (Math.fabs(event.delta_y) > 0.0) {
					send_scroll_event((int) Math.ceil(event.delta_y), "vertical");
				}

				return Gdk.EVENT_STOP;
			}
		}
	}

	private void primary_activate(Gdk.EventButton event) {
		try {
			dbus_item.activate((int) event.x_root, (int) event.y_root);
		} catch (DBusError e) {
			// this happens if the application doesn't implement the activate dbus method
			debug("Failed to call activate method on StatusNotifier item: %s", e.message);
		} catch (IOError e) {
			warning("Failed to call activate method on StatusNotifier item: %s", e.message);
		}
	}

	private void secondary_activate(Gdk.EventButton event) {
		try {
			dbus_item.secondary_activate((int) event.x_root, (int) event.y_root);
		} catch (DBusError e) {
			// this happens if the application doesn't implement the secondary activate dbus method
			debug("Failed to call secondary activate method on StatusNotifier item: %s", e.message);
		} catch (IOError e) {
			warning("Failed to call secondary activate method on StatusNotifier item: %s", e.message);
		}
	}

	private void show_context_menu(Gdk.EventButton event) {
		if (context_menu != null) {
			context_menu.popup_at_pointer(event);
		} else try {
			dbus_item.context_menu((int) event.x_root, (int) event.y_root);
		} catch (DBusError e) {
			// this happens if the application doesn't implement the context menu dbus method
			debug("Failed to show context menu on StatusNotifier item: %s", e.message);
		} catch (IOError e) {
			warning("Failed to show context menu on StatusNotifier item: %s", e.message);
		}
	}

	private void send_scroll_event(int delta, string orientation) {
		try {
			dbus_item.scroll(delta, orientation);
		} catch (DBusError e) {
			// this happens if the application doesn't implement the scroll dbus method
			debug("Failed to call scroll method on StatusNotifier item: %s", e.message);
		} catch (IOError e) {
			warning("Failed to call scroll method on StatusNotifier item: %s", e.message);
		}
	}

	public void resize(int applet_size) {
		target_icon_size = (int) Math.round(TARGET_ICON_SCALE * applet_size);
		reset_icon();
	}
}
