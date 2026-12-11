/*
	Copyright (C) 2016 - 2025
	Part of the Battle for Wesnoth Project https://www.wesnoth.org/

	This program is free software; you can redistribute it and/or modify
	it under the terms of the GNU General Public License as published by
	the Free Software Foundation; either version 2 of the License, or
	(at your option) any later version.
	This program is distributed in the hope that it will be useful,
	but WITHOUT ANY WARRANTY.

	See the COPYING file for more details.
*/

#define GETTEXT_DOMAIN "wesnoth-lib"

#include "gui/dialogs/unit_advance.hpp"

#include "gui/widgets/button.hpp"
#include "gui/widgets/drawing.hpp"
#include "gui/widgets/listbox.hpp"
#include "gui/widgets/unit_preview_pane.hpp"
#include "gui/widgets/window.hpp"
#include "units/unit.hpp"
#include "units/types.hpp"
#include "help/help.hpp"

#include <functional>

namespace gui2::dialogs
{

REGISTER_DIALOG(unit_advance)

namespace
{
/**
 * The portrait of an advancement option (Android fork): the sample's own portrait (gender, variation, a custom one
 * kept across advancements). A sample that shows its type's portrait may get another one from the unit's variables:
 * [advance_portrait] type=<type id> image=<path> (written by an add-on in a "pre advance" event, e.g. the look the
 * unit will wear after the level-up). Empty when the unit has no portrait (its sprite is in the list already).
 */
std::string advance_portrait(const unit& sample)
{
	std::string img = sample.big_profile();
	if(img == sample.type().big_profile() || img == sample.absolute_image()) {
		for(const config& c : sample.variables().child_range("advance_portrait")) {
			if(c["type"].str() == sample.type_id() && !c["image"].empty()) {
				img = c["image"].str();
				break;
			}
		}
	}
	if(img.empty() || img == sample.absolute_image()) {
		return "";
	}
	return img;
}
} // namespace

unit_advance::unit_advance(const std::vector<unit_const_ptr>& samples, std::size_t real)
	: modal_dialog(window_id())
	, previews_(samples)
	, selected_index_(0)
	, last_real_advancement_(real)
{
}

void unit_advance::pre_show()
{
	listbox& list = find_widget<listbox>("advance_choice");

	connect_signal_notify_modified(list, std::bind(&unit_advance::list_item_clicked, this));

	keyboard_capture(&list);

	connect_signal_mouse_left_click(
		find_widget<button>("show_help"),
		std::bind(&unit_advance::show_help, this));

	for(std::size_t i = 0; i < previews_.size(); i++) {
		const unit& sample = *previews_[i];

		widget_data row_data;
		widget_item column;

		std::string image_string, name = sample.type_name();

		// This checks if we've finished iterating over the last unit type advancements
		// and are into the modification-based advancements.
		if(i >= last_real_advancement_) {
			const auto range = sample.get_modifications().child_range("advancement");
			const auto& back = range.back();

			if(back.has_attribute("image")) {
				image_string = back["image"].str();
			}

			name = back["description"].str();
		}

		if(image_string.empty()) {
			image_string = sample.type().image() + sample.image_mods();
		}

		column["label"] = image_string;
		row_data.emplace("advancement_image", column);

		column["label"] = name;
		row_data.emplace("advancement_name", column);

		list.add_row(row_data);
	}

	list_item_clicked();

	// Disable ESC existing
	set_escape_disabled(true);
}

void unit_advance::list_item_clicked()
{
	const int selected_row
		= find_widget<listbox>("advance_choice").get_selected_row();

	if(selected_row == -1) {
		return;
	}

	find_widget<unit_preview_pane>("advancement_details")
		.set_display_data(*previews_[selected_row]);

	// optional: only a window definition with this drawing shows portraits (Android overlay unit_advance.cfg)
	if(auto portrait = find_widget<drawing>("advancement_portrait", false, false)) {
		const std::string img = advance_portrait(*previews_[selected_row]);
		portrait->set_label(img);
		portrait->set_visible(img.empty() ? widget::visibility::hidden : widget::visibility::visible);
	}
}

void unit_advance::show_help()
{
	help::show_help("advancement");
}

void unit_advance::post_show()
{
	if(get_retval() == retval::OK) {
		selected_index_ = find_widget<listbox>("advance_choice")
			.get_selected_row();
	}
}

} // namespace dialogs
