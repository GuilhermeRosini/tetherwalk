# SPDX-License-Identifier: GPL-3.0-or-later

## The update of this fork's downloads (the source "online" of update_check.gd), for the Windows and the Linux folder alike. The screens are
## update_flow.gd's. It follows the updater of Mario Party Trinity Online (by GuilhermeRosini, GPL-3.0).
##
## What is taken: only a full release (no draft, no pre-release) tagged v<version>-online, with a higher version than this one, over HTTPS, from
## the releases of the repository portal/local-release.sh wrote into the build, and only with the SHA-256 GitHub lists for the file. These
## releases carry no signature of their own: whoever can publish in that repository can publish an update.
##
## How it takes this program's place, all inside the program's own folder:
##   WORK/new: the files of the archive. A link, or a path out of its one folder, refuses the whole archive.
##   WORK/old: each file is swapped by two renames, the one in place into old and the new one out of new, the program itself last (Windows
##     renames a program that runs, and its DLLs). If one fails, all go back.
##   What is not in the archive is never touched. The next start removes WORK; a swap cut short (the power went) is undone there: old then
##     has files but not the program.
##
## Since 0.4.1 a download shows the program and FILES only; the emulator's library has to sit beside the program, so it is hidden. An older copy
## that updates still has everything loose: the first start of the new one removes what now lives in FILES, and nothing else.
extends RefCounted

const UC := preload("res://update_check.gd")

const WORK := ".update"
const FILES := "arquivos"
# loose files of the downloads up to 0.4.0 whose name in the new ones is another
const LOOSE: Array[String] = ["Tetherwalk.sh", "libmgba_godot.linux.template_release.x86_64.so"]
const PACKAGES := {"windows": "windows-x64.zip", "linux": "linux-x64.tar.gz"}
const TRIES := 15 # a file an antivirus is reading: again, for 3 s
const WAIT_MS := 200

# The checks point these at a server and a folder of their own; a build never does
static var api := "https://api.github.com"
static var site := "https://github.com"
static var folder_override := ""
static var program_override := ""

static var _exe := OS.get_executable_path() # read before any swap: Linux then names the file where it was moved to, in WORK/old


## The version of this download ("0.4.0"), the third word of its update.txt; "" in any other build
static func version(baked_file := UC.BAKED) -> String:
	if not FileAccess.file_exists(baked_file):
		return ""
	var parts := FileAccess.get_file_as_string(baked_file).strip_edges().split(" ", false)
	return parts[2] if parts.size() >= 3 and parts[0] == "online" and not UC.segments(parts[2]).is_empty() else ""


static func page(repo: String) -> String:
	return "%s/%s/releases/latest" % [site, repo]


# ---- looking ------------------------------------------------------------------------------------------------------------------------

## The highest version in GitHub's list of releases that has a file for `platform`: {ok, version, name, notes, file}
static func parse(text: String, repo: String, platform: String) -> Dictionary:
	var data: Variant = JSON.parse_string(text)
	if not data is Array:
		return {"ok": false, "error": "not a list of releases"}
	var best := {"ok": false, "error": "no release"}
	for rel: Variant in data:
		if not rel is Dictionary or not is_same(rel.get("draft"), false) or not is_same(rel.get("prerelease"), false):
			continue
		var tag := RegEx.create_from_string("^v(\\d+(\\.\\d+){1,3})-online$").search(str(rel.get("tag_name", "")))
		if tag == null:
			continue
		var v := tag.get_string(1)
		var file := _file_of(rel, repo, v, platform)
		if not file.is_empty() and (not best.ok or UC.is_newer(v, best.version)):
			best = {"ok": true, "version": v, "name": str(rel.get("name", "")).left(80), "notes": UC.release_summary(str(rel.get("body", ""))).left(600), "file": file}
	return best


static func _file_of(rel: Dictionary, repo: String, v: String, platform: String) -> Dictionary:
	var want := "TetherwalkOnline-v%s-%s" % [v, PACKAGES.get(platform, "?")]
	for a in UC._assets(rel):
		if str(a.get("name", "")) != want:
			continue
		var url := str(a.get("browser_download_url", ""))
		var digest := str(a.get("digest", ""))
		var sha := digest.trim_prefix("sha256:")
		if url.begins_with("%s/%s/releases/download/" % [site, repo]) and not url.contains("..") and digest != sha and UC.is_sha256(sha):
			return {"url": url, "sha256": sha, "size": maxi(0, UC._whole(a.get("size", 0)))}
	return {}


## The same answer as update_check.gd's check(): {state, version, name, notes, file}
static func look(tree: SceneTree, repo: String, current: String, platform: String) -> Dictionary:
	if current == "" or not PACKAGES.has(platform) or RegEx.create_from_string("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$").search(repo) == null:
		return {"state": UC.DISABLED}
	var got := await UC.fetch_text(tree, "%s/repos/%s/releases?per_page=10" % [api, repo], ["Accept: application/vnd.github+json", "User-Agent: Tetherwalk"])
	if not got.ok:
		return {"state": UC.OFFLINE}
	var r := parse(got.body, repo, platform)
	if not r.ok:
		return {"state": UC.BROKEN, "error": r.error}
	r["state"] = UC.NEWER if UC.is_newer(r.version, current) else UC.NONE
	return r


# ---- putting it in place ------------------------------------------------------------------------------------------------------------

static func folder() -> String:
	return folder_override if folder_override != "" else _exe.get_base_dir()


static func program() -> String:
	return program_override if program_override != "" else _exe.get_file()


## Whether files can be made in the program's folder (asked before anything is downloaded)
static func can_write() -> bool:
	var at := folder().path_join(WORK)
	DirAccess.make_dir_recursive_absolute(at)
	var probe := at.path_join("probe")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	return DirAccess.remove_absolute(probe) == OK


## The checked archive into WORK/new. "" or a reason; nothing of the program in place is touched
static func unpack(archive: String) -> String:
	var to := folder().path_join(WORK).path_join("new")
	UC._wipe(to)
	if DirAccess.make_dir_recursive_absolute(to) != OK:
		return "cannot write"
	var why := ""
	if archive.ends_with(".zip"):
		why = str(UC.stage_windows(archive, to, program()).error)
	else:
		why = _untar(ProjectSettings.globalize_path(archive), to)
	if why == "" and not FileAccess.file_exists(to.path_join(program())):
		why = "no program in the archive"
	if why != "":
		UC._wipe(to)
	return why


# The system's own tar: it keeps which files can be run, and every Linux has it
static func _untar(archive: String, to: String) -> String:
	var names := []
	if OS.execute("tar", ["-tzf", archive], names) != 0:
		return "unreadable"
	var top := ""
	for n: String in str(names[0]).split("\n", false):
		top = n.get_slice("/", 0) if top == "" else top
		if not UC.safe_entry(n) or not n.begins_with(top + "/"):
			return "unsafe entry"
	var kinds := []
	if OS.execute("tar", ["-tvzf", archive], kinds) != 0:
		return "unreadable"
	for line: String in str(kinds[0]).split("\n", false):
		if not line[0] in ["-", "d"]: # a link, a device
			return "unsafe entry"
	return "" if OS.execute("tar", ["-xzf", archive, "-C", to, "--strip-components=1", "--no-same-owner"]) == 0 else "cannot write"


static func _files(at: String, under := "") -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(at.path_join(under))
	if d == null:
		return out
	d.include_hidden = true
	for f in d.get_files():
		out.append(under.path_join(f))
	for sub in d.get_directories():
		out.append_array(_files(at, under.path_join(sub)))
	return out


static func _move(from: String, to: String) -> bool:
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	for i in TRIES:
		if DirAccess.rename_absolute(from, to) == OK:
			return true
		OS.delay_msec(WAIT_MS)
	return false


## Swaps WORK/new in. "" or a reason, and then every file is the one it was
static func swap() -> String:
	var at := folder()
	var fresh := at.path_join(WORK).path_join("new")
	var old := at.path_join(WORK).path_join("old")
	UC._wipe(old)
	var files := _files(fresh)
	files.erase(program())
	files.append(program()) # last: with it in old, the swap is whole
	var put: Array[String] = []
	var kept: Array[String] = []
	for f in files:
		if FileAccess.file_exists(at.path_join(f)):
			if not _move(at.path_join(f), old.path_join(f)):
				return _undo(put, kept, "in use: " + f)
			kept.append(f)
		if not _move(fresh.path_join(f), at.path_join(f)):
			return _undo(put, kept, "cannot place: " + f)
		put.append(f)
	return ""


static func _undo(put: Array[String], kept: Array[String], why: String) -> String:
	var at := folder()
	for f in put:
		DirAccess.remove_absolute(at.path_join(f))
	for f in kept:
		if not _move(at.path_join(WORK).path_join("old").path_join(f), at.path_join(f)):
			why += "; not back: " + f
	return why


## Removes the loose files of a download up to 0.4.0: only those that are in FILES too, and LOOSE. How many
static func clear_loose() -> int:
	var at := folder()
	if not FileAccess.file_exists(at.path_join(FILES).path_join("lua/coop_main.lua")) or not FileAccess.file_exists(at.path_join("lua/coop_main.lua")):
		return 0
	var n := 0
	var dirs := {}
	for f: String in LOOSE + _files(at.path_join(FILES)):
		if f == "lua/coop_main.lua" or not FileAccess.file_exists(at.path_join(f)):
			continue
		n += 1 if DirAccess.remove_absolute(at.path_join(f)) == OK else 0
		var d := f.get_base_dir()
		while d != "":
			dirs[d] = true
			d = d.get_base_dir()
	if DirAccess.remove_absolute(at.path_join("lua/coop_main.lua")) == OK: # the last one: cut short, the next start goes on
		n += 1
	dirs["lua"] = true
	var deep := dirs.keys()
	deep.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	for d: String in deep:
		DirAccess.remove_absolute(at.path_join(d)) # refused while the player has something of their own in it
	return n


## Windows shows a file whatever its name: the library beside the program is marked hidden there
static func hide_library() -> void:
	if not OS.has_feature("windows"):
		return
	for f in DirAccess.get_files_at(folder()):
		if f.begins_with("libmgba_godot.") and f.ends_with(".dll"):
			FileAccess.set_hidden_attribute(folder().path_join(f), true)


## At every start: removes what an update left, after undoing one that was cut short. "" , "done" or "undone"
static func tidy() -> String:
	var work := folder().path_join(WORK)
	if not DirAccess.dir_exists_absolute(work):
		return ""
	var old := work.path_join("old")
	var left := _files(old)
	var cut := not left.is_empty() and not left.has(program())
	if cut:
		for f in left:
			DirAccess.remove_absolute(folder().path_join(f))
			if not _move(old.path_join(f), folder().path_join(f)):
				return "undone" # the rest at the next start
	UC._wipe(work)
	DirAccess.remove_absolute(work)
	return "undone" if cut else "done"


## Starts the program in place once this one has ended. The caller quits right after
static func start_again() -> void:
	var args := Array(OS.get_cmdline_args()).filter(func(a: String) -> bool: return not a.contains("://")) # not the room of an old invitation
	if OS.has_feature("windows"):
		OS.set_restart_on_exit(true, PackedStringArray(args))
		return
	var launcher := "Jogar.sh" if FileAccess.file_exists(folder().path_join("Jogar.sh")) else program()
	OS.create_process("sh", ["-c", START_LINUX, "sh", str(OS.get_process_id()), folder(), launcher] + args)


# Waits for the process to end (10 s at most), and a second more for what its launcher closes after it
const START_LINUX := 'pid=$1; cd "$2" || exit 1; run=$3; shift 3; n=0; while kill -0 "$pid" 2>/dev/null && [ $n -lt 50 ]; do sleep 0.2; n=$((n+1)); done; sleep 1; exec "./$run" "$@"'
