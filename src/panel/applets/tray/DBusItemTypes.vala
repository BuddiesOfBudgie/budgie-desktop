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

public enum Status {
	PASSIVE,
	ACTIVE,
	NEEDSATTENTION;

	public static Status from_string(string status) {
		switch (status) {
			case "Passive":
				return Status.PASSIVE;
			case "NeedsAttention":
				return Status.NEEDSATTENTION;
			case "Active":
			default:
				return Status.ACTIVE;
		}
	}
}

public struct SnIconPixmap {
	int width;
	int height;
	uint8[] data;
}

public SnIconPixmap[] get_pixmap_from_variant(Variant value) {
	SnIconPixmap[] ret = {};

	if (!value.is_of_type(VariantType.ARRAY)) {
		return ret;
	}

	for (int i = 0; i < value.n_children(); i++) {
		var child = value.get_child_value(i);
		SnIconPixmap pixmap = {};

		pixmap.width = child.get_child_value(0).get_int32();
		pixmap.height = child.get_child_value(1).get_int32();
		pixmap.data = child.get_child_value(2).get_data_as_bytes().get_data();

		ret += pixmap;
	}

	return ret;
}

public struct SnTooltip {
	string icon_name;
	SnIconPixmap[] icon_data;
	string title;
	string markup;
}

public SnTooltip? get_tooltip_from_variant(Variant value) {
	SnTooltip tooltip = {};

	// Quirk for TeamViewer
	if (value.is_of_type(VariantType.STRING)) {
		tooltip.title = value.get_string();
		return tooltip;
	}

	if (value.get_type_string() != "(sa(iiay)ss)") {
		return null;
	}

	tooltip.title = value.get_child_value(2).get_string();
	tooltip.markup = value.get_child_value(3).get_string();

	return tooltip;
}
