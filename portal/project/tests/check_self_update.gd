# SPDX-License-Identifier: GPL-3.0-or-later

## The update of this fork's downloads (self_update.gd and its part of update_flow.gd): what is taken, and the swap of the files in a folder
## that stands for the program's. Run by portal/self-update.test.mjs, which serves the releases.
extends SceneTree

const SU := preload("res://self_update.gd")
const UC := preload("res://update_check.gd")
const UpdateFlow := preload("res://update_flow.gd")
const ChoiceDialog := preload("res://choice_dialog.gd")
const REPO := "owner/repo"

var failed := 0
var dir := ""


class FakeHost:
	extends Node
	var cfg := ConfigFile.new()
	var running := false

	func _game_running() -> bool:
		return running


func ok(name: String, cond: bool, detail := "") -> void:
	print("SELF %s=%s %s" % [name, "ok" if cond else "FAIL", "" if cond else detail])
	if not cond:
		failed += 1


func arg(k: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % k):
			return a.substr(k.length() + 3)
	return ""


func put(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	FileAccess.open(path, FileAccess.WRITE).store_string(text)


func read(f: String) -> String:
	return FileAccess.get_file_as_string(dir.path_join(f)) if FileAccess.file_exists(dir.path_join(f)) else "(none)"


## The program of version 1 with a player's own file beside it
func install(name: String) -> void:
	dir = arg("dir").path_join(name)
	SU.folder_override = dir
	SU.program_override = "Tetherwalk.x86_64"
	put(dir.path_join("Tetherwalk.x86_64"), "program 1")
	put(dir.path_join("lua/coop_main.lua"), "lua 1")
	put(dir.path_join("my notes.txt"), "mine")


func is_version(n: int) -> bool:
	return read("Tetherwalk.x86_64") == "program %d" % n and read("lua/coop_main.lua") == "lua %d" % n and read("my notes.txt") == "mine"


func release(v: String, over := {}) -> Dictionary:
	var assets := []
	for p in SU.PACKAGES.values():
		var n := "TetherwalkOnline-v%s-%s" % [v, p]
		assets.append({"name": n, "browser_download_url": "https://github.com/owner/repo/releases/download/v%s-online/%s" % [v, n], "digest": "sha256:" + "c".repeat(64), "size": 9})
	var r := {"tag_name": "v%s-online" % v, "name": v, "body": "What is new.\n\n---\n\nThe rest", "draft": false, "prerelease": false, "assets": assets}
	r.merge(over, true)
	return r


func found(list: Array, platform := "linux") -> String:
	return str(SU.parse(JSON.stringify(list), REPO, platform).get("version", ""))


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# ---- what is taken
	var r := SU.parse(JSON.stringify([release("0.4.0"), release("0.10.0"), release("0.9.1")]), REPO, "windows")
	ok("the_highest_version", r.ok and r.version == "0.10.0" and str(r.file.url).ends_with("windows-x64.zip") and r.notes == "What is new.", str(r))
	ok("linux_has_its_own_file", str(SU.parse(JSON.stringify([release("0.4.0")]), REPO, "linux").file.url).ends_with("linux-x64.tar.gz"))
	ok("no_draft_no_prerelease", found([release("0.6.0", {"draft": true}), release("0.5.0", {"prerelease": true}), release("0.4.0")]) == "0.4.0")
	ok("only_this_forks_tags", found([release("0.6.0", {"tag_name": "v0.6.0"}), release("0.5.0", {"tag_name": "x"})]) == "")
	ok("a_release_without_files_is_passed_over", found([release("0.6.0", {"assets": []}), release("0.5.0")]) == "0.5.0")
	for bad: Array in [["digest", ""], ["digest", "c".repeat(64)], ["digest", "sha256:zz"], ["browser_download_url", "https://example.com/x.tar.gz"],
			["browser_download_url", "https://github.com/other/repo/releases/download/v/x"], ["browser_download_url", "https://github.com/owner/repo/releases/download/../../x"]]:
		var rel := release("0.6.0")
		for a in rel.assets:
			a[bad[0]] = bad[1]
		ok("refused_%s_%s" % [bad[0], str(bad[1]).left(40).validate_filename()], found([rel]) == "")
	for junk in ["", "<html>", "{}", "[]", "[1,null,{}]", '[{"draft":false,"prerelease":false,"tag_name":5,"assets":7}]', '[{"draft":false,"prerelease":false,"tag_name":"v1.0-online","assets":[1,{"name":2}]}]']:
		ok("junk_%d_is_answered" % junk.length(), not SU.parse(junk, REPO, "linux").ok)
	put(arg("dir").path_join("update.txt"), "online owner/repo 0.4.0\n")
	ok("the_build_names_its_version", SU.version(arg("dir").path_join("update.txt")) == "0.4.0" and SU.version("res://none.txt") == "")
	ok("and_its_repository", UC.settings(ConfigFile.new(), arg("dir").path_join("update.txt")) == {"source": "online", "url": "owner/repo", "key": ""})

	# ---- the swap
	install("plain")
	ok("the_folder_can_be_written", SU.can_write())
	ok("unpacks", SU.unpack(arg("good")) == "" and is_version(1), "the program in place is not touched yet")
	ok("swaps", SU.swap() == "" and is_version(2) and read("new.txt") == "new", read("Tetherwalk.x86_64"))
	ok("what_can_be_run_still_can", OS.get_name() != "Linux" or FileAccess.get_unix_permissions(dir.path_join("Tetherwalk.x86_64")) & FileAccess.UNIX_EXECUTE_OWNER != 0)
	ok("the_next_start_tidies", SU.tidy() == "done" and is_version(2) and not DirAccess.dir_exists_absolute(dir.path_join(SU.WORK)))
	ok("and_then_has_nothing_to_do", SU.tidy() == "")
	install("zip")
	ok("the_zip_too", SU.unpack(arg("zip")) == "" and SU.swap() == "" and is_version(2))
	for bad in ["link", "outside", "noprogram", "cut"]:
		install(bad)
		ok("refuses_%s" % bad, SU.unpack(arg(bad)) != "" and is_version(1) and not FileAccess.file_exists(dir.path_join(SU.WORK + "/new/Tetherwalk.x86_64")))
	# a download up to 0.4.0, everything loose, becomes one with arquivos/
	install("tidied")
	for n: String in ["licenses/a.txt", "LICENSE", "Tetherwalk.sh", "libmgba_godot.linux.template_release.x86_64.so"]:
		put(dir.path_join(n), "1")
	put(dir.path_join("lua/mine.txt"), "mine")
	ok("no_arquivos_nothing_goes", SU.clear_loose() == 0 and is_version(1) and read("Tetherwalk.sh") == "1")
	ok("the_new_folder_comes_in", SU.unpack(arg("folder")) == "" and SU.swap() == "" and read("arquivos/lua/coop_main.lua") == "lua 2")
	ok("the_loose_files_go", SU.clear_loose() == 5 and Array(DirAccess.get_files_at(dir)) == ["Tetherwalk.x86_64", "my notes.txt"], str(DirAccess.get_files_at(dir)))
	ok("only_they_go", read("lua/mine.txt") == "mine" and read("my notes.txt") == "mine" and read("arquivos/licenses/a.txt") == "2" and not DirAccess.dir_exists_absolute(dir.path_join("licenses")))
	ok("once", SU.clear_loose() == 0)
	# one file cannot be placed: a folder of the player's has its name
	install("blocked")
	put(dir.path_join("new.txt/kept.txt"), "in the way")
	SU.unpack(arg("good"))
	ok("a_failed_swap_goes_back", SU.swap().begins_with("cannot place") and is_version(1) and read("new.txt/kept.txt") == "in the way", read("Tetherwalk.x86_64"))
	# the power went in the middle: the new files are in place, the program is not
	install("power")
	put(dir.path_join(SU.WORK + "/old/lua/coop_main.lua"), "lua 1")
	put(dir.path_join("lua/coop_main.lua"), "lua 2")
	ok("a_swap_cut_short_is_undone", SU.tidy() == "undone" and is_version(1))

	# ---- the whole way, from the button
	SU.api = arg("base")
	SU.site = arg("base")
	install("flow")
	var host := FakeHost.new()
	root.add_child(host)
	host.cfg.set_value("portal", "update_source", "online")
	host.cfg.set_value("portal", "update_url", REPO)
	var flow := UpdateFlow.new(host)
	flow.platform_override = "linux"
	flow.version_override = "0.4.0"
	flow.quit_on_apply = false
	await flow.start()
	ok("a_launch_only_marks_the_button", ChoiceDialog.current() == null and flow.line() == "New version: 0.5.0", flow.line())
	flow.offer()
	ok("the_lobby_does_not_ask_either", ChoiceDialog.current() == null)
	await flow.manual()
	var d := ChoiceDialog.current()
	ok("the_button_asks", d != null and d.find_child("update_now", true, false) != null and str(d.body_text).contains("0.5.0") and str(d.body_text).contains("Faster"), str(d))
	(d.find_child("update_now", true, false) as Button).pressed.emit()
	for i in 200:
		if is_version(2):
			break
		await create_timer(0.05).timeout
	ok("and_the_new_version_is_in_place", is_version(2) and not flow.busy, read("Tetherwalk.x86_64"))
	ChoiceDialog.reset()
	flow.pending = {}
	flow.version_override = "0.5.0"
	await flow.manual()
	ok("then_it_is_the_latest", ChoiceDialog.current() != null and str(ChoiceDialog.current().body_text) == "You have the latest version." and flow.line() == "You have version 0.5.0")
	ChoiceDialog.reset()
	SU.api = arg("closed")
	await flow.manual()
	ok("offline_is_said", ChoiceDialog.current() != null and str(ChoiceDialog.current().body_text).begins_with("Could not check"))
	ChoiceDialog.reset()
	host.running = true
	flow.pending = {"version": "0.6.0"}
	flow.offer(true)
	ok("never_during_a_game", ChoiceDialog.current() == null)
	print("SELF done failed=%d" % failed)
	quit(1 if failed > 0 else 0)
