# Changelog

User-facing release notes for Media Centaur. Internal refactors, test
changes, and dependency bumps with no user impact are omitted here —
see the git history for the full engineering trail.

## v2.23.0 — 2026-12-27

### New

- **A file that holds two or more episodes counts as all of them.** A file named for several episodes (S01E06-E07), or whose length matches a two-part episode, is now added to every episode it holds, where it used to be added to the first one only. Each episode keeps its own row on the series page, marked "6–7 in one file"; the file plays once, finishing it marks every episode watched, and the later episodes are no longer downloaded again.
- **The Episode mapping page can place a file on several episodes in a row.** Next to the menu for a file's episode there is a second one for the last episode it holds. Files already in your library that are named for several episodes are corrected when the app starts, and what you watched stays watched.
- **Letterboxd ratings beside a film's synopsis.** A film's page shows its ratings from Letterboxd, and selecting them opens the film on Letterboxd. You can turn it off under Settings → Feature Flags; it replaces the Letterboxd links setting and its button.
- **A download that ran out of releases to try stays on the Downloads page, in a Failed group on its Activity tab.** It shows which releases were tried and why the last one failed, and stays until you dismiss it, you download the same title again, or the title arrives in your library. It used to disappear from the tab at once.

### Improved

- **An episode whose download fails gets another release until one works or none is left.** It used to give up after four failed releases, even with others untried. Releases that failed before for that episode are not chosen automatically again.
- **When a season pack fails, its episodes are searched for together.** They get another season pack when one fits, otherwise a release each, by the same rules as a first search.
- **Each file of a season pack marks only its own episode as arrived.** The first file used to mark every episode of the pack, including one the pack did not contain. A pack that finishes without an episode now gets that episode searched for separately.
- **When a download asks you which release to pick, you can decline to pick.** The question used to stay until you chose a release. While something is downloading it offers Keep this release, which lets that download carry on. When nothing is downloading it offers Let the app pick.
- **Pick a different release covers every episode waiting on the release you replace.** The releases that hold the most of those episodes are listed first, and one that failed before is listed last and marked "Failed before".
- **The count on the Downloads entry in the sidebar includes everything waiting on you.** It used to count download plans to approve; it now adds questions about which release to pick and downloads in the Failed group.
- **A download that the client reports as failed is replaced at once.** It used to take up to 15 minutes.
- **The setting for how long to keep searching after a download fails is gone.** A download now tries every release it can find and then stops. To look for new releases later, press Search again on it, or track the title's releases.

### Fixed

- **A download waited forever when SABnzbd marked it failed without a message, or when the download client never accepted it. The next release is now tried.**
- **Search again on one episode could download a whole season pack without asking.**
- **Picking a different release could leave an episode with nothing downloading and nothing searching.**
- **Cancelling or replacing a download could delete files of it that were already in your library.**

## v2.22.2 — 2026-12-25

### Improved

- **The in-app guide describes the new prowlarr-stack installer.** prowlarr-stack is the optional installer for Prowlarr and the download clients. The Setup chapter used to describe the old installer; it now says what the new one asks and how to change your answers afterwards. If you don't use it, nothing changes for you.
- **On macOS 14 or older, installing or updating Media Centaur stops with a message that it needs macOS 15.** Recent versions already needed macOS 15, but the installer failed there with an unclear error.

### Fixed

- **The in-app guide wrongly said that the Downloads page can't show or cancel SABnzbd downloads. It now says that it can.**

## v2.22.1 — 2026-12-23

### Improved

- **Importing waits for a working TMDB key.** Files found in your media directories are imported once a TMDB key is saved and its connection test has passed, and files found before then are imported as soon as it passes. If the TMDB row in Settings reads Not tested, press Test, or new files will not be imported.
- **Home, Library and Status say when files are waiting for a TMDB key.** An empty Home or Library shows "Connect TMDB to import your media" with a button to the TMDB settings, and the Media import tile on Status names the same fix.
- **Saving a connection in Settings tests it.** The TMDB, Prowlarr and download client forms have one Save button, which stores what you typed and runs the connection test. The form closes when the test passes.
- **A movie file that runs far shorter or longer than its film waits in Review.** It used to be added to your library automatically. Review shows both lengths, and approving the file there adds it.

### Fixed

- **On a new install, files found before the TMDB key was entered never appeared in the Library or in Review.**
- **Security update.**

## v2.22.0 — 2026-12-20

### New

- **Episode files are checked against the episode they are named for.** A new episode file that runs far shorter or longer than its episode does on TMDB, or that carries another episode's title, now waits on the Episode mapping page, where you choose its episode. Files already in your library are checked the same way.
- **A season filed one episode off is corrected in one step.** When a download numbers its episodes differently than TMDB (it counted a special as episode 1), every file lands on the wrong episode. The Episode mapping page now says so in one sentence, and its Confirm matches button moves them all, with your watch progress.
- **Tracking switches on an empty download plan.** When a search finds nothing to download, the plan shows the title's Track release dates and Auto-grab switches, so you can leave the title to be fetched later.

### Improved

- **A film that is still in theaters is not downloaded automatically.** Until a film is out for the home, a download that claims streaming or disc quality is a fake, often with malware beside a short video, so automatic downloads now turn these down. With no home release date on TMDB, the film counts as in theaters for 180 days from its opening.
- **A download that contains a program or script is cancelled within seconds.** It used to take up to 15 minutes, long enough for a fast download to finish. The download is deleted and another one is tried.
- **When a title has two files, the higher-resolution one plays.** Which of the two played, and which one the title's page described, used to vary from place to place.
- **Deleting one of an episode's two files removes that file only.** The episode, its other file and your watch progress stay.
- **Movie searches find downloads named differently than the title on TMDB.** A movie is now searched by its IMDb id as well as its name.
- **An episode download that carries another episode's title is not chosen automatically.** You can still pick it by hand.

### Fixed

- **A film whose original title has no Latin letters (Japanese or Russian, for example) showed "planning crashed".**
- **A download named like "Season 2 - 05" was counted as the whole season, so the rest of the season was never downloaded.**
- **A video's subtitle tracks could list in a different order from one visit to the next.**
- **Security update.**

## v2.21.0 — 2026-12-11

### Improved

- **Subtitle files in a video's folder are picked up automatically.** Add, rename or delete a subtitle file next to a movie or an episode and the subtitle languages on its page follow within seconds. The Refresh movie subtitles button in Settings → Maintenance is gone.

### Fixed

- **Subtitles added to a video's folder after the video was already in your library were missing from its page and from a paired TV or phone.**

## v2.20.9 — 2026-12-10

### Fixed

- **Back closes a title after you delete its files.** Deleting a title's last files from Manage left the window open on the title, where Back did nothing and the arrows moved around the page behind it. Back now closes it.
- **Delete all is ready again when a deleted title comes back.** If a title was imported again while its window was still open, Delete all stayed greyed out as "Deleting…".
- **Security update for a component the pages are built with.**

## v2.20.8 — 2026-12-09

### Fixed

- **On a phone, no button is outlined before you touch the screen.** The app on a phone used to open with the remote's highlight on the first button, and on the prompt during playback, until the first tap.
- **Security update for a component the pages are built with.**

## v2.20.7 — 2026-12-08

### Improved

- **The TV and phone app can tell Media Centaur from another server.** Every page now says it belongs to Media Centaur, so an upcoming version of the app can show "This address isn't Media Centaur" when a mistyped address reaches something else, such as a router's page.

## v2.20.6 — 2026-12-06

### New

- **The Android app's own log shows up in Media Centaur's log.** With app version 0.4.3 or newer, what the app on a TV or phone records about itself (page loads, connecting, failures) appears in the log under that player, with the time on the device's clock. A problem on the device can now be read on the computer.

### Improved

- **Two connections fighting over one player are named on the Status page.** If two copies of the app connect as the same TV or phone, each cuts the other off and playback controls work only about half the time. Status now shows a warning that says so and what to do: close the app on that device and open it again.

### Fixed

- **Pressing Play on a TV or phone no longer does nothing when its connection dropped at that moment.** If the device's connection was lost just as a film was starting, the film never started and nothing said why. Media Centaur now starts it again as soon as the device reconnects.

## v2.20.5 — 2026-12-06

### Improved

- **Audio, subtitles and picture are one tap away on a phone.** While a film or episode plays in the app on a phone, a tap on the picture now shows a button at the top right that opens the player's menu. Before, the menu's button appeared only while the film was paused. A TV is unchanged.
- **The player's menu is easier to read on a phone.** While the menu is open, the playback controls behind it are hidden instead of showing through.

### Fixed

- **The title no longer overlaps the controls when you pause on a phone.** Pausing moved the title up into the ten-seconds-back button.
- **Skip Intro and Next Episode no longer show a remote's OK hint on a phone.** The buttons are tapped there, so the hint is gone. A TV still shows it.

## v2.20.4 — 2026-12-05

### Improved

- **A download that is still under way reads "In progress".** On a download's details, each film or episode that had not finished was labelled "Trying", and so was the release being downloaded for it. The word suggested a problem when there was none. Both now read "In progress".

## v2.20.3 — 2026-12-05

### New

- **A series download plan shows the results it rejected.** When a search finds nothing usable for a series, the plan now offers the same rejected list a movie plan has: every result the search left out, with the reason beside it. The list is grouped by reason. A list longer than 100 results shows the first 100 and counts the rest.

### Improved

- **Fansub release names are understood on a one-season show.** A release named like `[Group] Title - 05` states an episode and no season. On a show with exactly one season, search, the download plan and the import now read it as an episode of season 1, and a group-tagged name with no episode number as the complete series. On a show with more than one season these names are read as before.
- **A resolution written as numbers is recognised.** A release name carrying `1920x1080` is read as 1080p, and `3840x2160` as 4K.
- **Episode Mapping says what each file is and why it waits.** Each row shows the file name, with the full path in its tooltip, and what the name says in words. Each show's heading says why its files are waiting. The episode picker lists episodes under a heading per season, specials first, and marks an episode that already has a file. Confirm matches is available once a file has an episode chosen.

### Fixed

- **A special numbered after the last episode is no longer filed as a regular episode.** On a one-season show, a file whose name has an episode number and no season, and whose number is past the end of the season, was filed as a season 1 episode that does not exist. It now goes to Episode Mapping, where you choose what it is. A name that states its season is filed as before.
- **A subtitle track with no language tag is remembered.** Choosing a subtitle track that carries no language tag was saved as subtitles turned off, so the next episode played without subtitles. The choice is now remembered and applied again, and the title's details show it as Untagged subtitles.
- **Skip Intro appears once when a release marks two intro chapters in a row.** Some releases name the scene before the theme `Opening` and the theme itself `Intro`. Skip Intro appeared on the first and skipped only to the theme. It now appears on the last of consecutive intro chapters and skips past the intro.

## v2.20.2 — 2026-12-04

### Fixed

- **A single failed artwork download no longer shows up as an issue on Status.** When TMDB's image server dropped one connection, Status listed it as its own issue, and it stayed there until the next update. One failed download is now just a line in the log. Status still raises an issue when most artwork downloads are failing, and clears it once they recover. The missing artwork is fetched again the next time it is needed.

## v2.20.1 — 2026-12-03

### Improved

- **Review and Downloads sit at the bottom of the sidebar.** They now lead the lower group, above your profile, Status and Settings, keeping their order and their full brightness. The top of the sidebar is for watching: Home, Library, Watchlist, Search, Apps, then Social.

### Fixed

- **The player opens again after the latest mpv update.** On systems with mpv 0.42, starting playback could close the player at once. It now opens as before.
- **The next episode plays on its own again.** With mpv 0.42, the player closed at the end of an episode instead of rolling into the next one. It now continues to the next episode as it used to.
- **Security fixes in the text formatting component.** An update to the component that renders formatted text closes several reported weaknesses.

## v2.20.0 — 2026-11-27

### Improved

- **A title you don't have shows who made it and who is in it.** Open a title from Home's Coming Up, a Search shelf, your Watchlist or a friend's review, and the details now show the director (for a series, its creators) and a strip of the top-billed cast with their photos and characters, under the synopsis. A title in your library still keeps its full cast behind the Cast button.

### Fixed

- **A security fix in the database layer.** An update to the component that manages database connections closes a reported weakness.

## v2.19.4 — 2026-11-22

### Fixed

- **Restarting no longer closes an ongoing problem on the Status page.** If a download client, Prowlarr, TMDB or a relay was down when Media Centaur restarted, its issue used to close and then open again a few minutes later as a new one. The issue now stays open, keeping its count and when it started, until the service is seen working again. A single missed check no longer closes an open issue either.

## v2.19.3 — 2026-11-21

### Fixed

- **A failed grab no longer fills Status with duplicate issues.** One failed grab used to produce up to three warnings. Now each failure is recorded once. When Prowlarr or a download client is unreachable, the existing connection issue on Status already covers it, so no separate issue opens. When Prowlarr has restarted and lost the release since you searched, Media Centaur searches again without raising an issue. Only a grab that Prowlarr actually refuses appears on Status, and it names the release.

## v2.19.2 — 2026-11-21

### New

- **Settings can take your connections from prowlarr-stack.** If you run prowlarr-stack, Media Centaur reads the connection file it writes. Settings → Acquisition and the setup flow's Prowlarr step show any connections that differ from your saved ones. Choose *Accept and test* to save Prowlarr and both download clients and test each one. Choose *Decline* to hide the card until a value changes. Nothing is applied in part: if the file can't be used, for example because it has an unknown format or other users on the machine can write to it, the card says why.

### Improved

- **The Status page says which download client is down, and why.** When a download client stops answering, the issue lists each client with its address, how long it has been offline and what went wrong. For example, it says when nothing is listening at the address, or when another program answers on the client's port.
- **Status warns when finished downloads won't be imported.** If prowlarr-stack's folder for finished downloads is missing, or isn't inside one of your media directories, Status and the Downloads page say so, since nothing that lands there would reach your library.

### Fixed

- **Security fixes in the web framework.** Updates to the components behind every page close three reported weaknesses. One of them let a crafted message crash the part of the server that tracks connected pages.

## v2.19.1 — 2026-11-18

### Improved

- **The Local API flag is now "Local Downloads API", listed under Downloads.** Under Settings → Feature Flags the flag sits directly below Downloads, which it needs, so it is clear why it disappears when Downloads is off. Its Settings section carries the same name. Nothing about the API itself changes.

## v2.19.0 — 2026-11-18

### New

- **Discovery is now the Search page.** The page has a new name, a magnifying glass in the sidebar and the address `/search`. Use it to find a film or series by name. It is always available: no feature flag switches it off.
- **Downloads is a feature you can switch off.** Under Settings → Feature Flags, *Downloads* covers the Downloads page, the Download button on a title and Auto-grab, and it is on by default. Off, the page and its sidebar entry are gone, no title offers Download, and nothing asks Prowlarr or a download client. Downloads already queued are kept and resume when you switch it back on. Search and your watchlist keep working.
- **New releases on Search has its own flag.** *New releases on Search* fetches new film releases for the Search page's New Releases shelf, and is on by default. Off, nothing is fetched and the Search page is its search field and your other shelves.
- **A Local API for scripts and agents.** With the *Local API* flag on, a script or agent on your network can search for releases, start and follow downloads, read a title's state, plan chosen seasons and episodes, and turn Auto-grab on and off for a title. It is off by default and needs Downloads to be on. The wiki's Local API page has the details.

### Improved

- **Release search is a tab on Downloads.** Searching Prowlarr for a specific release moved from the top of the Downloads page into a third tab, with a note that points to the Search page for finding a title by name.

### Fixed

- **A plan that an automatic download refused now waits for you.** It used to be retried without a person choosing, and a title could be planned twice.

## v2.18.1 — 2026-11-18

### Fixed

- **Artwork is no longer lost for titles added while artwork downloads are off.** A movie or episode imported while Settings had artwork downloads turned off used to get no poster, backdrop or logo, and turning downloads back on did not bring it back. The artwork now waits and downloads once you turn artwork downloads on again.
- **A security fix in the web server.** An update to the component that handles uploads closes a reported weakness in how it limits the size of an upload.

## v2.18.0 — 2026-11-17

### Improved

- **A series with missing episodes says why the releases it found did not work.** When a search returns releases but none can fill the missing episodes, the line under the verdict in Downloads now counts them by reason, for example "1 flagged suspicious, 2 didn't match this title, 1 had other episodes."
- **The release picker tells a different title apart from the wrong episodes.** A release of the right show that holds none of the episodes you want is now counted as "had other episodes" instead of "didn't match this title".

### Fixed

- **An episode release posted before the episode aired is no longer downloaded.** The automatic retry now rejects it, and the release picker leaves it out. An episode with no known air date is not affected.
- **You are no longer asked about a season pack that is flagged as suspicious.** When the search for one episode runs out, Media Centaur asks whether to download a season pack that holds it. A pack that is flagged, or was posted before the episode aired, no longer prompts that question.

## v2.17.0 — 2026-11-15

### New

- **Play continues a series from the last episode you finished, on a rewatch too.** Media Centaur now remembers the last episode you finished in each series and each movie collection, and Play goes to the one after it. Starting a finished series over and watching a few episodes used to send Play back to the first episode; it now carries on with the next one. When you have finished the last episode, Play reads *Watch again*.
- **A torrent with no video in it is dropped and the next release is tried.** As soon as the download client knows a torrent's files, Media Centaur checks them. A torrent with no video file, or with a program in it, is cancelled and the next release takes its place. This needs qBittorrent; SABnzbd downloads are not checked this way.
- **A movie release posted before the movie came out is rejected.** A release dated earlier than the movie's first release cannot be the movie, so it is no longer offered or downloaded. Episodes are checked against their air date the same way. A title with no known date is not affected.

### Improved

- **A watched episode you are rewatching keeps its check.** The row now shows the check together with the progress line and the time remaining. Before, the check disappeared for as long as the episode was part-way through. The same holds for movies in a collection and for extras. The round control beside the row follows the check alone: it reads *Mark unwatched* on a watched item and *Mark watched* on any other.
- **The progress bars, Continue Watching and Play agree.** The library grid, the detail page and Continue Watching all read one account of where you are in a title, so a bar no longer says one thing while Play offers another.
- **Less than a minute of playback does not count as started.** Opening an episode and closing it within 60 seconds leaves it as it was: it does not become the episode Play resumes, and it does not enter Continue Watching.
- **The release picker says what it left out.** When you choose a release by hand in Downloads, the card now states how many releases were left out and why, and lists a flagged release after the clean ones, marked as flagged.
- **Your database is upgraded when Media Centaur starts.** Changes to stored data, including the one-time conversion of your watch progress in this version, are applied at every start before anything reads the database, so the installer and the application can no longer disagree about its state. Before an upgrade changes anything, a copy of the database is saved in a `snapshots` folder beside it; the newest three copies are kept.

### Fixed

- **Choosing a release by hand for a movie finds the same releases as the automatic search.** The card searched in a way that missed the movie category and could list releases of other titles. It now searches as the automatic search does and lists only releases that match the movie.

## v2.16.1 — 2026-11-10

### Fixed

- **v2.16.0 did not start.** The application read one of your Settings before its database was open and exited at once, so a computer updated to v2.16.0 kept restarting it. If yours is on v2.16.0, the in-app updater cannot run: re-run the installer (`curl -fsSL https://raw.githubusercontent.com/media-centaur/media-centaur/main/installer/install.sh | sh`), which installs this version and keeps your settings, data and cache, as the [Troubleshooting page](https://github.com/media-centaur/media-centaur/wiki/Troubleshooting#reset-by-re-running-the-installer) describes. Installs still on v2.15.2 or earlier update from Settings as usual.

## v2.16.0 — 2026-11-10

### Improved

- **A fault in one part of Media Centaur stays in that part.** File watching, media import, playback, downloads, the Social connections and every other subsystem now recover on their own when something inside them keeps failing. Before, a run of failures anywhere could take the whole application down, web page included, until it was restarted.
- **Services you switch off stay off.** Under Settings → Services, a service you turned off no longer comes back when something next to it restarts, and nothing of it runs until you switch it on again. Your settings are applied before anything starts, so a disabled service is no longer started and then stopped at every launch.
- **The page backdrop downloads at your screen's size.** The TV and a phone now fetch the hero picture at the width that fills their display instead of the full 4K image, so less data moves and the picture appears sooner on each rotation. A 4K desktop still gets the full-size image.

### Fixed

- **The Artwork downloads toggle survives a restart.** Switching off artwork downloads under Settings → Services was forgotten the next time Media Centaur started. It now stays off, like the other toggles.
- **A Downloads search finishes even if you leave the page.** Starting a search and then moving to another page, or reloading, used to leave it marked *Search was interrupted — Retry to resume*. The search now runs to the end on its own and its results are waiting when you come back.
- **Discovery no longer raises the keyboard on a phone.** Arriving on Discovery with a tap put the cursor in the search box, so the on-screen keyboard covered the page. The box now takes focus only when you tap it. Nothing changes on a desktop.

## v2.15.2 — 2026-11-08

### Improved

- **Turning off Remote players takes effect right away.** Under Settings → Feature Flags, switching it off now stops anything playing on a paired device, sends its open page to the pairing screen and cuts off its video files. Before, a device that was already connected carried on until it reloaded.

### Fixed

- **An expired pairing code no longer gets stuck in Settings → Players.** The code now disappears when its five minutes are up, and *Start pairing* comes back. Before, the old code stayed on screen, Cancel did nothing and you had to reload the page.
- **A file that can't load on a paired device now says so.** The viewing is reported as failed instead of quietly ending as if the film had finished.
- **A paired device whose app restarts during a film no longer shows as still playing.** The viewing ends with your place saved, so you can resume it.
- **A device left playing something Media Centaur can't track is now stopped.** After a restart of the computer, a device playing a file the library no longer knows used to play on with no way to control it from the remote.
- **Web pages can no longer reach Media Centaur by pointing their own domain at your computer.** If you run a reverse proxy on the same computer, it must now send a local `Host` name such as `localhost`, or requests are refused. The [reverse proxy section](https://github.com/media-centaur/media-centaur/wiki/Running-as-a-Service#reverse-proxy-optional) has the one-line change for Caddy; nginx's default already works.
- **The Pair card mentions phones.** Settings → Players now tells you to install the app on an Android TV or a phone.

## v2.15.1 — 2026-11-08

### Improved

- **The Social feed fits more on a phone.** Each entry now puts the poster on the left with the words beside it: who did what on the first line, the title under it, then the actions and the time across the bottom. Entries are about a third shorter than before, so roughly twice as many fit on the screen, and the space that used to sit empty beside the poster is gone. Nothing changes on a desktop or a TV.
- **Profile pictures on a phone are full size again.** *Who's watching?* shows two profiles to a row at the same picture size as the desktop, filling the width of the screen instead of leaving a gutter on each side. The **Add profile** name field sits in the row like any tile.

## v2.15.0 — 2026-11-08

### New

- **Move your place in a series from the Watchlist.** On a series you follow, the line under its title that reads *Caught up through S02E05* (or *2 episodes out*) now opens a panel. Pick a season from the list, newest first, and the season's episodes appear as dated chips: blue for the ones you have seen or have, amber for the ones out that you don't have yet, grey for the ones not aired. Press a chip to choose it, or *Latest aired* to jump to the newest episode, or *Nothing yet* to start the series over; the chips recolour at once so you can see what the move means, and nothing changes until you press *Set point*. Cancel, a click outside or Back leave your place as it was. The row's one-press *Caught up* button works as before. Auto-grab wants everything after the point you set.

### Improved

- **A title you own opens to the film, not its downloads.** The details of a series in your Library no longer end with the tracking card (Track release dates, Auto-grab, Caught up through, release dates). Those controls live on the Watchlist, where you choose and follow a series; the modal keeps *Download more of this show* and the missing-episode shortcut.

### Fixed

- **The first arrow press inside a panel opened from a row lands where you expect.** With a keyboard or remote, opening a panel from a control on a Watchlist row then pressing an arrow moved to the wrong item on the first press.

## v2.14.0 — 2026-11-07

### Improved

- **A player's card reads like the rest of Settings.** Under **Settings → Players**, each paired TV or phone now shows what it is, its connection and when it paired first, with the **Name** field beneath them in the same full-width row every other text setting uses. Renaming works as before: the name is saved when you press Enter or leave the field.

## v2.13.0 — 2026-11-07

### New

- **Media Centaur on your phone.** With the TV app (0.4.0) installed on an Android phone, the app now lays itself out for the phone's screen: you browse holding it upright, the main navigation is a bar along the bottom (Home, Library, Discovery, Social and, with more than one profile, the profile switcher), and every button and row is sized for a finger. The watchlist is reached through *See all* on Discovery and Home. Review, Downloads, Apps, Status and Settings stay on the computer and the TV.
- **Touch controls while watching.** On a phone, starting a title turns the screen to landscape and a tap on the picture shows the controls: Back at the top left, ten seconds back and forward around play/pause, and *Audio, subtitles & picture* while paused. The progress bar is a slider too: press and drag with the time shown over the thumb, and the film seeks when you let go. A tap on the bar still jumps to that point.
- **A plan opens where you asked for it.** Pressing *Download* on a title in your Library, on Discovery, in Social or on your Watchlist opens the download plan right there, instead of taking you to the Downloads page. Cancel leaves you where you were. The Downloads page still lists every draft and opens them as before.

### Improved

- **Sharper text on the TV.** The TV app draws the page a step larger, so every letter gets more pixels on a 4K panel fed a 1080p picture and the jagged edges are gone.
- **Crisper artwork on high-resolution screens.** The Continue Watching logos and the Coming Up backdrops now pick a larger image when your screen can show it.
- **Messages keep out of the camera cutout.** On a phone, a confirmation message at the top of the screen starts below the camera hole, and its *Undo* is big enough for a finger.

## v2.12.0 — 2026-11-07

### New

- **Rename a player.** Each paired TV or phone under **Settings → Players** has its name in an editable field; the new name is saved when you press Enter or leave the field.
- **See which device each player is.** Each player's card in **Settings → Players** shows the device's model, its Android version and the TV app version, with an icon for a TV, phone or tablet. It also shows whether the player is connected now, or when and from which network address it was last seen. The device details need version 0.3.0 of the TV app. A device paired from a web browser shows that browser and its platform instead.
- **Every player on Status → Playback.** The Playback page now lists this computer and each paired player, with whether it is connected and what it is playing, for which profile. If a TV or phone loses its connection partway through a film, its row says *waiting for the player* while this computer waits up to a minute for it to come back.

### Fixed

- **The Home hero no longer repeats Continue Watching.** The large title at the top of Home is no longer one of the first four titles in Continue Watching, so the top of the page doesn't show the same title twice.
- **Fewer false error reports from players.** A TV or phone whose connection timed out, or that opened a second connection by mistake, no longer shows up on the Status page as an error.

## v2.11.0 — 2026-11-07

### New

- **Watch on your phone.** The Media Centaur TV app now installs and runs on an Android phone as well, and plays your library over Wi-Fi. Tap the picture to show or hide the controls, tap the progress bar to jump to that point, and tap the button in the middle to pause or play. Tap outside the menu to close it. A TV shows none of these touch controls. The phone needs version 0.2.0 of the TV app.
- **Fill width for films with black bars.** Some films have black bars inside the picture itself, so they play as a small box in the middle of the screen. The player's menu (**Audio, subtitles & picture**) now has a picture setting, **Fill width**, that enlarges the picture to the screen's width. It is remembered for that title. On a TV or phone, it needs version 0.2.0 of the TV app.

### Improved

- **Each playback choice is remembered on its own.** Audio, subtitles and the picture are now three separate choices per title. Changing the subtitles no longer forgets the audio language you picked for that show, and switching back to the original choice is remembered too.
- **Default in every column of the player's menu.** Each column starts with **Default**, marked while that setting follows your language preferences, with what it plays now. Choosing it clears your choice for that title, so the setting follows your preferences again. Your existing audio and subtitle choices carry over.
- **Playback keeps going after an error.** If the app's control of a film fails partway through, it reconnects to the player and the film carries on, with its progress saved and its controls back on screen. If it fails again within a minute, the player is stopped instead of being left playing without controls.

### Fixed

- **Left and Right in the player's menu switch columns again.** On a TV, pressing Left or Right in the audio and subtitles menu closed the whole menu instead of moving to the next column.
- **No Next Episode at the start of a file.** Some episodes offered **Next Episode** at 0:00, as if the credits were already playing.

## v2.10.2 — 2026-11-07

### Improved

- **The app remembers who's watching.** With more than one profile, the browser you pick a profile in keeps that choice through browser and computer restarts, until you switch from the sidebar. Before, every restart opened on **Who's watching?** again. After this update you pick once more; from then on the choice is remembered. A paired player also stays paired through restarts.
- **Review is easier to spot.** When imported files are waiting for you, the **Review** entry now appears in the main group at the top of the sidebar, just above **Downloads**, instead of among the dimmer entries at the bottom.

### Fixed

- **Discovery's search box keeps its focus.** After clicking into the search box and typing, the box could quietly lose focus when results arrived, so Ctrl+Backspace emptied the whole search and jumped back to the banner. The box now keeps focus, and Ctrl+Backspace deletes a word as usual.

## v2.10.1 — 2026-11-06

### Improved

- **Auto-grab starts within seconds.** Switching a title to Auto-grab now plans its missing aired episodes about 20 seconds later, instead of waiting up to fifteen minutes for the next check. If you switch it back off within those 20 seconds, nothing is searched for, so an accidental click costs nothing.
- **Out Now is for what needs you.** Discovery's Out Now no longer lists titles set to Auto-grab, because the app is already getting them. A download that fails shows on the Downloads page.
- **Discovery's hero shows something new.** The large banner at the top of Discovery no longer features a title you already have; owned titles belong to Home's banner.

### Fixed

- **Only what you do is shared with friends.** Background maintenance that changes your watchlist, such as a repair after an update, no longer posts those changes to your friends as if you had made them.
- **See all on Home's Coming Up lines up.** When the See all tile shares a column with other titles, it now sits in its own slot instead of one slot too high.

## v2.10.0 — 2026-11-06

### New

- **Coming Up scrolls.** Home's Coming Up shows up to seven of the titles you track: the soonest in the large tile, the rest in columns of three beside it that scroll right, like the other rows. It now ends in a **See all** tile, which you can reach with the keyboard, a remote or a gamepad, and which opens the Watchlist page. **See all →** above the row opens the Watchlist too, whether or not Discovery is on.

### Fixed

- **Coming Up no longer drops titles behind busy series.** A few weekly series used to fill the row's list before later titles were counted, so a show airing later in the three months never appeared. Every tracked title in the window now counts, and a tile's "+ N more" counts every upcoming episode in that window.

## v2.9.0 — 2026-11-06

### New

- **The download plan is one list.** When you press Download on a title, the plan's window now reads top to bottom as what you'll get and what you won't: each release the planner chose, with the episodes it covers drawn beneath its name, then whatever is not covered — episodes still being searched, episodes available only in lower quality, episodes not found, a season pack you can opt into, episodes you dropped — each on its own line with its decision at the end (**Take lower quality for this show**, **Search again**, **Grab the pack**). Every episode appears once, in the line that explains it; the episode grid and the separate release list are gone, and so are the stacked warning boxes. A coloured edge now marks only a line that needs a decision, so a plan where everything was found shows none.
- **The verdict stays in view.** The one sentence that says where the plan stands — "Everything you asked for was found.", "No indexer had anything for these episodes.", or what the search is doing right now — sits under the title and stays there however far you scroll the list. The step-by-step **How we searched** record is always shown at the foot of the list instead of hiding behind a toggle.
- **Approve is always in reach.** Cancel, Download, Stop searching, Discard, Approve plan and Add to watchlist sit in a band at the bottom of the window that stays put while the list scrolls — no more scrolling past a long season to find the button.

### Fixed

- **The artwork no longer jumps.** Opening a season in the episode picker, opening a release's other options, or the plan changing while you look at it used to re-crop the backdrop and slide its fade. The picture now holds still on every title window — the plan window, a title's details, a download's window — and a short window fades its artwork out cleanly at the bottom edge.
- **Hover or focus an episode cell to see which episode it is.** The line of text under the grid that used to name the episode is replaced by the same tooltip the rest of the app uses, which also works with a remote or gamepad.
- **A series with many missing episodes no longer lists every one of them under the verdict.** The not-found line shows them as cells instead; on a TV, a 54-episode list used to fill the window.

## v2.8.0 — 2026-11-06

### New

- **Download just the latest season.** A series' download menu now reads **First missing season**, **All seasons**, **Latest season** and **Choose episodes**. **Latest season** downloads the aired episodes of the newest season that you don't have yet. It appears for series with more than one season. The plain Download button still gets the first missing season.
- **Grab new episodes as they air.** A switch beside Download puts the series on Auto-grab while it downloads what has aired so far, so you no longer have to go back for the rest of the season. It is on by default for **Latest season**, and appears for a series that is not on your watchlist and still has episodes to come.
- **Series you've watched, on the Watchlist page.** A closed **Series you've watched** group lists the series in your library that you have watched but never added to your watchlist, leaving out ended and cancelled ones. Each row's menu reads **Not listed**; pick Tracking or Auto-grab there to follow the series.
- **Between seasons.** Followed series that have nothing new out and no date for their next episode move into a closed **Between seasons** group, out of the way of the series that are airing.
- **Discovery shows new seasons of the series you follow,** including the ones already in your library. A season that is out appears on **Out Now** labelled with its season ("Season 18"), and a dated one appears on **Coming Up** with its date ("Season 6 · Nov 9").

### Fixed

- **Following a series you already have starts from what you've watched.** Episodes after the last one you finished are wanted, and episodes already in your library are recognised as had, so Auto-grab no longer misses the episodes in between or fetches files you already have. If you haven't watched the series, it starts from the newest aired episode, as before. Series you followed before this update link to your library automatically.
- **An owned series you follow shows Tracking or Auto-grab** in search results and on Discovery, ahead of **In library**.

## v2.7.0 — 2026-11-05

### Fixed

- **Escape in Review's match bar goes back to the list.** The bar's search box arrives filled in with the title of the files you ticked; pressing Escape there used to wipe that search before a second press left the bar. One press now returns to the list and keeps the search.
- **Left from the search results returns to the list,** onto the row you came from. It used to stop at the first result.

## v2.6.0 — 2026-11-05

### New

- **Review matches many files at once.** Review → Identity is now one list of every file that waits, sorted by the name each was read as, with a divider wherever the title changes. Tick a row, a title's divider (every file under it), or everything the filter shows, and a bar appears under the list: it has already searched for the first ticked title, and pressing a result matches every ticked file to it in one go. Six episodes that arrived in six separate folders take one press instead of six searches. The bar also offers **Accept best guesses** (each ticked file under its own best guess), **Dismiss**, **Delete** and **Clear**; the list switches between **Waiting**, **Importing** and **Dismissed**, and Dismissed files come back with **Restore**.
- **Review remembers your answers.** When you match files, the name they were read as is remembered, and later files read the same way skip Review and go straight to the library. **Settings → Media Import** lists the names you have answered, each with **Forget**.
- **Files Media Centaur downloaded place themselves.** When TMDB cannot place a downloaded file by its release name, or only guesses at the title the download was for, the file takes the title it was downloaded as instead of waiting in Review.
- **Review says when a file contradicts its download.** A downloaded file whose name confidently matches a different title from the one you downloaded now waits in Review marked **Grab wanted** and the title you asked for, so you can pick between them. It used to read "Unsure" with a score that could pass 100%.
- **Two database migrations run on update** — one for remembered answers, one for the title a download asked for. Nothing you need to do.

### Improved

- **A file waiting in Review picks up parser fixes on the next rescan.** Its title, year and best guess refresh; a file you already matched that could not be added keeps your match and the reason.
- **Review by keyboard, remote and gamepad.** The cursor starts on the list; Up reaches the Waiting / Importing / Dismissed choice and the filter, Enter ticks the focused row, Right or Down reaches the bar and its results, and Escape or B returns to the list.

### Fixed

- **A release name ending in "Signed"** (a sign-language-interpreted broadcast) no longer puts "Signed" into the title, so it finds the right show.

## v2.5.0 — 2026-11-05

### New

- **A download's window now tells you what happened, episode by episode.** Open a download on the Downloads page and its coverage board lists each episode by season with one word for where it stands — Landed, Trying, Needs a pick, Gave up or Cancelled — and what it cost ("Landed · 28th release", "Cancelled · 47 releases failed"). Press an episode to see every release that was tried for it: the release, its quality, how it ended and, when the download client gave up on it, the client's own words. A season with an episode that gave up or was cancelled opens on its own. A single film gets the same row.
- **The window's header spans the whole goal** ("5 seasons · 30 episodes", or a film's year) and carries a facts line under it: who started the download (you, or Auto-grab), when, how long it ran, how many releases it tried and how it ended.
- **History reads as a story, not a log.** Repeated events fold into one row with a count ("Release abandoned — download failed ×3 · S04E01, S04E04, S04E05"), the six most recent rows are always shown, and the rest wait behind **Show the full log**, fifty at a time. New entries name the episode and the release they are about.
- **Search again.** A download that gave up on some episodes, or that you cancelled part-way, offers **Search again**: it plans the episodes that never arrived as a fresh download and skips every release already tried, so it only picks up releases that are new since.
- **A database migration runs on update.** Each release attempt now keeps the download client's reason for abandoning it, which the coverage board shows. Nothing you need to do.

### Improved

- **One set of words for downloading.** The app now says **download** for the thing you asked for, **job** for an item in your download client, and **release** for one candidate tried — on the Downloads page, in the window, in the plan dialog, in Settings and in the guide. The section for client items nothing here started is **Other jobs**; the download's own states read Active, Done, Partly done, Gave up and Cancelled.
- **The download window by keyboard, remote and gamepad.** The cursor starts on the coverage board; Up and Down walk the seasons and episodes, Enter opens an episode's releases, Right steps onto an episode's swap control, Down past the board reaches the window's buttons and then History, and Escape or B closes it from anywhere.
- **The download window is light on the TV.** Where the worst case used to render a thousand rows, it now renders a bounded page.
- **The guide has a Downloads chapter** describing the window, its states and what each control does.
- **A finished download no longer carries a stale-activity warning.** "Last activity" in amber or red now appears on active downloads only; a download that finished days ago is not a problem.
- **Every page is reachable by keyboard, remote and gamepad.** Social, the Watchlist, Downloads, Watch history, Apps, Status, Setup, the Console, Review and Episode mapping each gained the controls their keyboard and gamepad users were missing, and the remaining keyboard traps are gone.
- **Armed buttons say "Press again",** never "click", since a remote or a gamepad presses.

### Fixed

- **A failed release no longer retries forever.** When your download client could not finish a release (missing articles, no seeders), the next one was tried every fifteen minutes with no end; one show went through 48 releases per episode overnight. Each failed release now counts as an attempt, the fourth gives up on that episode, and every search skips releases that already failed. With Auto-grab on, a given-up episode stays wanted and release tracking looks again on its own.
- **The watch-history heatmap is a picture again,** not a day filter that narrowed the list under it.
- **The profile switcher opens on the current profile.**
- **The Downloads History filter** draws with the house control instead of hand-made chips.
- **Pressing Down onto a shorter last row of the library grid** lands on its last card instead of stopping.
- **Adding a profile:** Escape or B cancels the form and keeps the cursor on the add tile; Settings → Players' TV app link is a navigation item; an unknown Settings section says so once.
- **Review and Episode mapping:** the search form no longer swallows every key; its field, type and Cancel are ordinary controls, and each file's decision buttons are one row.
- **Status:** the report wizard, the issue view, drill-in links and recently added posters are all reachable; the subsystem tiles are a shelf.
- **Setup:** Skip the tour is reachable, Remove on a media directory asks twice and is no longer the step's first stop.
- **The Console's clear button asks twice in place** instead of opening the browser's own dialog.
- **Apps keeps one navigation item per card** and walks the Steam picker by position.

## v2.4.1 — 2026-11-04

### New

- **Edit or remove your review.** Opening Review on a title you already reviewed brings back what you said — the verdict pressed, your words in the box, and when you reviewed it — with **Save** to change it and **Remove review** to withdraw it. Your review also shows on the title's page, under the action row, as *You* with its glyph and words, and the pencil there reads **Edit your review**.

### Improved

- **The Review dialog says what you are saying.** It opens on the sentence *You ___ this*: press **Dislike**, **Like** or **Love** and the blank fills with that glyph and word; press it again to clear it. The verdicts carry their glyphs, the box counts down once 100 characters remain, and the button reads **Share**. The dialog no longer repeats the title's overview, and no longer prints a relay count or a list of who will see the review.
- **Review by keyboard or remote.** The dialog is now on the path from the title page: Enter on the pencil lands on the verdicts, Down walks to the box and the buttons, Enter in the box starts typing and Escape stops, and Back closes the dialog onto the title page beneath it instead of the page behind that.

### Fixed

- **Pressing a verdict no longer erases your review.** Typing words and then pressing Like, Love or Dislike kept the verdict and threw away the text. The words now stay through any press.
- **Escape in the review box no longer closes the title page underneath,** and no longer clears what you typed.

## v2.4.0 — 2026-11-04

### New

- **Discovery.** A new page for the titles you do not own yet, built like Home: a search box for any movie or show on TMDB, a hero for the most notable new release with Add to watchlist, Download and More info, and shelves — **Out Now** (titles on your watchlist that can be watched at home), **New Releases** (US digital releases of the last two weeks, refreshed daily and when the feature starts), **Reviewed by Friends**, and your **Watchlist** by stage (In Theaters, Coming Up). Every poster opens the title; hover one for its bookmark, Download and Ignore. Discovery needs a TMDB key and says so without one. It is on by default and no longer marked in development; an install that does not want it turns it off under Settings → Feature Flags, and nothing of it runs while it is off.
- **The Watchlist page.** Every title on your list at `/watchlist`, grouped by what you asked for — Auto-grab, Tracking, On your list, Ignored — with what Media Centaur knows about each one's releases: episodes out and the latest, the next dated episode, Between seasons or Ended, a movie's release stage and date. Change a title's rung, ignore it or remove it on the row; filter by type or search by name. Titles your library already has are on it too, marked. The page is there whether or not Discovery is on.
- **Caught up.** Tracking a series is about what comes next, so turning Track release dates on now takes you as caught up as of that moment: the latest aired episode becomes your caught-up point, and only what airs after it counts as out, is searched for by Auto-grab, or puts the show on Out Now. The point is shown on the title's page under the switches as **Caught up through**, with a season and an episode you can move, and a **Caught up** button that jumps to the latest aired episode; the Watchlist row carries the same button while episodes are out and says where you stand when none are. Earlier episodes are the Download button's job. A show you were already tracking keeps what it had.
- **Ignored, folded away.** The Ignored group on the Watchlist page is shut when you open the page and opens on a press or while a search matches; its rows show no poster and are not in the page's count. An ignored title keeps its own name and year, so it still reads after its TMDB record is let go.

### Improved

- **Incoming is now Downloads.** The page at `/downloads` holds release search, download plans, live downloads and the history of what landed, under two tabs, Activity and History. The Watchlist tab and the title search moved to Discovery, where your list is drawn by release stage. `/incoming` no longer exists and does not redirect; update any bookmark. Without Prowlarr the page says what to connect instead of showing the watchlist.
- **Home's Coming Up** opens a title in place when it is not in your library, and *See all* goes to Discovery.
- **The sidebar** reads Home, Library, Discovery, Watchlist, Downloads, Social, Apps.
- **A database migration runs on update.** Your watchlist gains the caught-up point and each title's name and year; a tracked series that had a start point recorded takes it as its caught-up point. Nothing else changes in your data.

### Fixed

- **A tracked series no longer sits on Out Now forever.** It is placed by its calendar — out while an episode after your point is not in your library, Coming Up at the next air date, otherwise off the shelves — instead of by the date its first episode aired.
- **Smoother shelves on the TV.** A shelf below the fold no longer stalls the first scroll that reveals it: its posters are decoded ahead, once the page is idle.

This release runs a database migration: the watchlist gains the caught-up point and each title's name and year, and a tracked series that had a start point recorded takes it as its caught-up point.

## v2.3.1 — 2026-11-01

### New

- **Settings → Feature Flags.** Every optional part of Media Centaur is now one switch on a single page: Social, Remote players, Apps, and Discovery. A feature that is off has no sidebar entry and no settings section, and nothing of it runs in the background. Its page says so and offers a **Turn on** button, so you can switch a feature back on from wherever you land.
- **Discovery, in development.** A new feature that will show movies that recently became available to stream, rent or buy, from TMDB. It is off by default and the page is empty for now; the row under Feature Flags marks it as in development, so you can turn it on to follow along as it takes shape.

### Improved

- **Turning Social off now turns all of it off.** Before, the switch only hid the sidebar entry while the Social page, its settings and the relay connections carried on. Now the page, the Social settings section, the Review control on title pages and the relay connections all go off together, and come back together when you turn it on.
- **Remote players is a feature you can switch off.** With it off, TVs and other devices on your network cannot pair or reach this install, and the Players settings section is hidden. It is on by default, so nothing changes unless you turn it off.
- **Apps moved to Feature Flags.** The Apps switch under Preferences is gone. If you had the launcher turned on, turn it on once more under Settings → Feature Flags; it is off by default.

## v2.2.3 — 2026-10-31

### Fixed

- **Home holds still between Continue Watching and Recently Added.** With the keyboard or a controller, moving down from Continue Watching to Recently Added pulled the page back up a little when your Home had no Coming Up section. Each shelf now stops so the shelf below it shows too, and the page never jumps back when you move down.

## v2.2.2 — 2026-10-30

### Fixed

- **A long film is no longer marked watched before its ending.** When a file has no chapter marking its credits, Media Centaur assumes the credits take the last tenth of it. On a long film that could be a quarter of an hour, so a film stopped 14 minutes from the end counted as finished. The credits are now assumed to run at most 8 minutes for a movie and 3 minutes for an episode, so a film counts as watched once you reach its closing minutes. Files with a credits chapter still finish where that chapter starts.

## v2.2.1 — 2026-10-28

### Fixed

- **Who's watching? is centred when you switch.** Opened from the sidebar, the profile picker sat left of centre on a wide screen. It now centres on the space beside the sidebar, as it does when the app starts.

## v2.2.0 — 2026-10-28

### Improved

- **The sidebar reads at a glance.** The entry for the page you are on is washed in its colour and its icon is lit; moving the pointer over it no longer dims the icon. A count of items waiting for you is now a small blue chip at the corner of the icon instead of a red label covering it, so blue means "something to look at" and the red dot on **Status** alone means "something is wrong". The System entries (your profile, **Status**, **Review**, **Settings**) sit at the bottom of the rail, apart from the Watch entries at the top.
- **The profile switcher wears your colour.** The sidebar's profile entry takes the active profile's colour for its wash and for the keyboard or controller ring, matching its icon. Moving onto it with the keyboard or a controller now opens the **Who's watching?** page like every other entry; switching still takes a press on a profile.
- **A bigger picker.** The tiles on **Who's watching?** are a third larger, and when you open the page from the sidebar it has the same dimmed backdrop as at start-up. With the keyboard or a controller, the ring on a tile follows its circle instead of boxing the tile and its name.

## v2.1.1 — 2026-10-27

### Fixed

- **Scrolling settles without a jolt.** When the keyboard, a controller or the TV remote scrolls a page or a row, the last few pixels used to crawl and then jump into place, most visibly when the Library returns to its top. The scroll now slows evenly and stops on its mark.

## v2.1.0 — 2026-10-27

### New

- **A read-only instance.** Setting `background_services = false` in `~/.config/media-centaur/media-centaur.toml` starts an instance that serves its pages and does nothing on its own: no folder watching, no importing, no downloads, no relay sync, no update check. Use it to look at a copy of your database without that copy changing anything.

### Improved

- **The sidebar is an icon rail.** The sidebar no longer expands. Each entry is an icon, and its name appears beside the rail when you hover it or move to it with the keyboard or a controller. The Collapse and Expand control is gone.
- **Controls on a TV show keys only.** On a paired TV, **Settings → Controls** shows the Key slot alone. The TV app is driven by the remote, so the Pad slot and the controller glyph choice are hidden there.
- **Smoother scrolling on the TV.** Pages served to the TV app no longer poll for a controller, so nothing runs beside a scroll.

### Fixed

- **Up to the top of the Library.** Moving up onto the first row of the Library brings the page back to its top, with the title and the filter bar in view. Before, the row stopped just under the bar and the top stayed scrolled off. On Home, moving onto a row's first tile brings the row all the way to its start.

## v2.0.0 — 2026-10-25

### New

- **Watch on your Android TV.** The new Media Centaur TV app shows your library on a Google TV or Android TV and plays it there with its own player, at the TV's native resolution and with HDR. It works as the computer does: resume, the next episode, progress and the finish prompt, under the profile you pick on the TV. The remote drives everything: the arrows and OK move around the pages, and during playback they seek and pause. Download the app from the [TV app's release page](https://github.com/media-centaur/media-centaur-android/releases/latest); **Settings → Players** links to it.
- **Pair a TV once.** **Settings → Players** shows a six-digit pairing code. Open the TV app, enter the code, and the TV joins your install. **Settings → Players** lists every paired TV and removes one with **Remove**. For a TV to reach the app, set `bind = "0.0.0.0"` in `~/.config/media-centaur/media-centaur.toml` and restart. By default the app still listens only on this computer.
- **Playback controls on the TV.** During playback, OK pauses and resumes, left and right seek 10 seconds, and up and down seek a minute. The remote's rewind and fast-forward keys seek 30 seconds. Skip Intro and Next Episode appear as on the computer. Pause and press down to reach **Audio & subtitles**, or press the remote's Menu key. Change the keys under **Settings → Controls → During playback on a TV**.
- **Arrows on the Home rows.** With a mouse, Continue Watching, Recently Added and a collection's movie rail show arrows at their edges to scroll the row.

### Improved

- **Back leaves the TV app.** On the TV, pressing Back from the main menu returns to the TV's home screen, as in other TV apps.
- **Smoother scrolling on the TV.** Pages on the TV skip the frosted-glass blur and draw the background in a way the TV can scroll without repainting, so rows and pages glide instead of stuttering.
- **Less memory for the Home backdrop.** The large picture behind Home is kept no bigger than your screen can show.

### Fixed

- **The season count is the show's.** A show's detail counted only the seasons in your library. It now shows how many seasons the show has.
- **The finish prompt fits on one line.** The prompt at the end of a movie or episode no longer wraps its caught-up switch onto a second line.

This release adds one table to your database, for paired players. It is created automatically when the app starts.

## v1.60.3 — 2026-10-25

### Fixed

- **Updating on a Mac switches to the new version.** On a Mac, every update — **Settings → System → Update now**, `media-centaur-install --update`, or running a newer installer — said it installed the new version, but the app kept running the old one. Updates now take effect. If you are on 1.60.1 or 1.60.2, use **Update now** once to reach this version. On 1.60.0 or earlier, run `~/.local/lib/media-centaur/current/bin/media-centaur-install --update` in Terminal instead.

## v1.60.2 — 2026-10-25

### Fixed

- **Updating on a Mac restarts the app.** On 1.60.1, running the installer again or using **Settings → System → Update now** installed the new version but left the app stopped, with "Bootstrap failed: 5: Input/output error". It now stops the running app, waits for it to exit, and starts the new version. From 1.60.1, **Update now** brings you here.
- **Settings shows the app's service on a Mac.** **Settings → System** said "Not running under systemd." on a Mac even when the app started at login, and hid the restart and stop controls. It now recognizes the Mac's login item, and **Stop** stops it.
- **A first install no longer prints a database error.** The first install could print "database is locked" while it set up the database. Nothing was wrong with the install, and the message no longer appears.

## v1.60.1 — 2026-10-25

### Fixed

- **Installing on a Mac starts the app.** The macOS installer stopped with "Bootstrap failed: 5: Input/output error", which left the app installed but not running. It now starts the app and sets it to start at login. If a load ever fails, the installer still prints its summary with the commands to start the app by hand.
- **The installer refuses to run with `sudo`.** On a Mac, installing with `sudo` skipped starting the app at login and left files owned by root in your home folder. On Linux it skipped the systemd service. The installer now stops with a message to run it as yourself.
- **Starting the app by hand works.** Running `bin/media_centaur start` yourself failed with "environment variable SECRET_KEY_BASE is missing". The app now reads `~/.config/media-centaur/secrets.env` however it is started.
- **Update now works on a Mac.** The in-app update could not start on macOS. If you are on 1.60.0 or earlier on a Mac, update once from the terminal with `~/.local/lib/media-centaur/current/bin/media-centaur-install --update`. After that, **Settings → System → Update now** works.
- **Both TMDB credentials work.** TMDB's **API Read Access Token**, the long one, was always rejected. The app now accepts it as well as the shorter **API Key**, so paste whichever one you copied from TMDB.

## v1.60.0 — 2026-10-21

### New

- **Every friend has a page.** Select a friend's name on the Social page to open their page: one row per title they have acted on, newest first, with the review's words in full, their rating and the episode on a series. Titles they are watching are there too, which the Feed leaves out. Beside the rows, **Your view of** a friend holds the settings that used to sit at the foot of their card: rename them, show their picture, pick their colour, hide them, and remove them. Your own page lists your activity. Each page has its own address, so the back button and a bookmark both work.
- **The Feed and a friend's page work with the keyboard and gamepad.** Up and Down move between rows, Select opens the title, and Right steps along a row's List, Download and Ignore buttons. On a friend's page, Down past the last row moves into the settings card.

### Improved

- **A Feed review shows all its words.** A review was cut off after two lines; it is now shown in full, and only a long review makes its row taller.
- **The Feed's review icon shows its grade.** The icon beside a review on the Feed is now drawn plain, silver or gold, as it is everywhere else in the app.
- **Security updates.** The built-in web server and its supporting libraries are updated to versions that fix several published security advisories.

### Fixed

- **A one-line review sits level with its author.** On a title's page, a short lead review sat higher than its author's picture; it is now centred beside it.
- **The selection ring fits a split button.** When a split button is selected with the keyboard or gamepad, the ring now outlines only the part that is selected.

## v1.59.0 — 2026-10-18

### New

- **Rebind a gamepad button.** In **Settings → Controls**, press the Pad keycap on a row, then press the button you want; that button now does the action. Press Escape to stop without changing anything.

### Improved

- **The Controls page works with the keyboard and gamepad.** Each binding is a row: press its keycap, then the key or button, to rebind it, or press **Unbind** beside it to clear it. **Reset all** sits at the top of the first card. Down moves between rows and Right steps into a row's controls. The edit buttons are always shown; they used to be invisible until you hovered a row.
- **The play button answers when you press it.** The button shrinks while held, springs back when you let go, and a ring fades from its edge, so you can tell the click landed while the player window opens.
- **Health-check issues show what the check found.** An issue raised by a health check on the Status page now opens to the check's findings instead of an empty box. The Social check lists every relay with its state, how long it has been in that state and its last error.

### Fixed

- **Titles with punctuation find releases.** A comma, `!`, `&`, `?` or `/` in a title made the indexer search return nothing, so a title like *Sample, the Movie* had no releases. Searches now drop the punctuation.
- **A movie in a collection finishes downloading as soon as it is imported.** A movie that belongs to a collection stayed at *Downloaded* for up to 15 minutes after it reached your library. It is now marked done when the import finishes.
- **A plan with no releases no longer asks for approval.** The Activity card said *Plan ready — review and approve* even when the search found nothing to approve. It now says the search came up empty and what you can do next.

## v1.58.0 — 2026-10-14

### Fixed

- **Automatic grabs never take a cam.** A cam, telesync, telecine, screener or workprint is a copy made before the retail release, and the resolution in its name, such as *CAM-Rip 1080p*, describes the file, not the picture. These copies passed the 1080p check before. Now they are never grabbed automatically, even for a title set to take lower quality. When one is the only release, the plan board reports the movie as available only in lower quality and labels the copy *Cam*, *Telesync* and so on, so you can still choose it by hand.
- **Releases found before this update follow the new rule too.** Saved search results now take their quality from the release name each time they are read, so a cam found earlier is not picked up later as a 1080p copy. The update runs a small database migration on first start to remove the old saved quality.

## v1.57.0 — 2026-10-13

### New

- **Every download on Incoming is drawn by where it is.** A usenet download shows its steps — fetch, download, verify, repair, unpack, move, done — and a torrent shows metadata, download, done. Finished steps are filled, the current one is lit, and the step's word sits beside a thin bar: a real fraction when your download client reports one, a moving highlight while it is working without a figure, so unpacking and moving no longer look stuck.

### Improved

- **Post-processing shows progress.** While SABnzbd verifies, repairs, unpacks or moves a download, the row and the pursuit card read the stage and its figure, for example *Unpacking · 45%*, instead of a bare state beside a filename.
- **One drawing of a download everywhere.** The pursuit row, **Other downloads** and the pursuit card now draw the same strip, so a download looks the same wherever you meet it.

### Fixed

- **A download SABnzbd is still fetching no longer shows a URL.** It reads *Fetching NZB…* until SABnzbd names it; the indexer link and its key never appear on the page.
- **No more "0:00:00" time left.** A download with nothing to estimate shows no time instead of a zero clock.

## v1.56.0 — 2026-10-12

### New

- **Follow everyone on your group's relay.** When you add a relay under **Settings → Social**, choose who to follow on it: **Everyone on this relay**, for a relay your group runs, or **Only people I add** (the default), for anything larger. On a relay set to Everyone, every member appears on your Friends tab and in your feed without anyone swapping keys. The select on the relay's row changes it later; switching a relay from Everyone to Only people I add drops the people you followed only through it.
- **Hide anyone.** Open a person's card on the Friends tab and press **Hide**: their reviews and watchlist activity leave the feed, the rail and title pages, and their card moves to a **Hidden** group at the end of the tab, where **Show** brings them back. Hiding is yours alone; they are not told.

### Improved

- **The card says how you follow someone.** The opened card's foot reads *added* and the date for a friend you added by key, or *on* the relay for someone you follow through a relay set to Everyone on this relay. **Remove friend** is offered only for a friend.
- **The Status page counts people.** The Social tile counts everyone you follow and show, friends and relay members alike.
- **A relay operator can remove someone for good.** With social-relay 0.8.0 or later, removing a member from the relay also deletes what they published there, so the group stops seeing it. If they are let back in, their Media Centaur publishes it again.

This update runs one database migration: your friends list becomes a contacts list that also holds hidden people and relay members, and every relay starts as **Only people I add**. Existing friends and relays behave exactly as before. It completes on its own.

## v1.55.1 — 2026-10-11

### Improved

- **Every profile has its own colour from the start.** A new profile takes the first of the eight colours nobody on your install has yet, so the circles on **Who's watching?** differ at a glance instead of all starting blue. Profiles that had no colour get one in this update: **Me** keeps the blue it was drawn in, and the others take the next free colours in order. Change any of them under **Settings → Profiles**.
- **Add profile is a circle in the row.** On **Who's watching?**, adding a person is now a dashed circle with a plus at the end of the row, in line with the others. Press it and the name field opens in its place, with **Add** and **Cancel**; Escape cancels too.
- **The circle you are already using is marked.** When you open **Who's watching?** from the sidebar to switch, your current profile's circle has a ring around it.
- **Circles respond to the pointer.** A profile circle lifts slightly under the mouse, so it reads as something to press.

This update runs one database migration, which gives every profile without a colour one. It completes on its own.

## v1.55.0 — 2026-10-11

### New

- **Profiles: one person, one set of watching.** Media Centaur now keeps watch progress, resume points, Continue Watching, the Watch History page and remembered audio and subtitle tracks per person. Add people under **Settings → Profiles**: each gets a name, an optional picture and a colour, and up to eight fit. Everything else stays the install's and is shared: the library, the watchlist, release tracking and downloads, Social, every setting and the Status page. A profile is not an account; there is no password, and every profile sees everything. An upgraded install has one profile, **Me**, which owns all the watching you already had, and behaves exactly as before until you add a second.
- **Who's watching?** With two or more profiles, the app opens on a page of circles, one per person; pick yours and the page you were headed for opens as you. The choice lasts until the browser closes. The arrows and Enter, or the gamepad, work here like anywhere else, and **Add profile** adds a person without leaving the page.
- **Switch from the sidebar.** The active profile's name heads the sidebar's **System** group, behind a person icon in that profile's colour. Press it and **Who's watching?** opens inside the app with the sidebar still there, so you can pick someone else or go anywhere else and stay who you are. A film already playing keeps recording under the person who started it until the player closes.
- **Remove a profile and its watching goes with it.** **Settings → Profiles → Remove profile** (press twice to confirm) clears that person's progress, history and remembered tracks and nothing else. The last profile can't be removed. A browser that was using the removed profile goes back to **Who's watching?**.

### Improved

- **Tooltips match the app.** Every hover label, from the sidebar's icons to the filenames and buttons on title pages, is now drawn by the app instead of the browser. It uses the app's theme and scale, stays on screen at the window's edge, wraps long paths, and appears on keyboard and gamepad focus, not just on hover.

### Fixed

- **The cursor ring on a season heading has a box to sit in.** With a keyboard or controller, the ring around a season's name in a show's episode list used to hug the bare text. It now surrounds a padded row that lines up with the episodes below it.

This update runs five database migrations. Your existing progress, history and track memory are moved to the **Me** profile; nothing is lost and the update completes on its own.

## v1.54.1 — 2026-10-05

### Improved

- **Buttons with an icon look evenly spaced.** Buttons that start with an icon, such as **Play** and **More info**, no longer have more space on the left than on the right.

## v1.54.0 — 2026-10-05

### New

- **Review or clear a show when you reach the end.** When you close the player after watching the newest episode of a show, its page opens with a row above its buttons. If the show has ended, the row says you finished it and offers **Review**, **Delete all files** (press twice to confirm) and **Done**. If the show is still airing, it says you're caught up and offers **Review**, **Track release dates** so the next episode shows on your watchlist, and **Done**. Finishing an earlier episode, or the last one you have downloaded when more have aired, shows nothing.
- **Movies in a collection get the row too.** Finishing a movie that belongs to a collection opens the collection on that movie, with **Review** for the movie and **Delete this file** for that movie's file only. The other movies in the collection are never touched.

### Improved

- **One setting for every title.** **Settings → Preferences → Ask after finishing a title** now covers movies and shows alike. It starts on; if you had turned off the old movie-only setting, turn this one off again.

### Fixed

- **Track release dates no longer shows on shows that have ended.** The switch now appears only while a show still has episodes to come.

## v1.53.0 — 2026-10-05

### New

- **Review or delete a movie right after you finish it.** When you close the player on a movie you watched to the end credits, or 90% of the way through, the movie's page opens with a row above its buttons: **Review** to share what you thought with friends, **Delete this file** to clear it off your drive (press twice to confirm), and **Done** to dismiss the row. If the movie's page was already open, the row appears on it without moving you. Movies that belong to a collection don't show it yet. Turn it off with **Settings → Preferences → Ask after finishing a movie**.

## v1.52.0 — 2026-10-05

### Improved

- **Connection latency charts show fast services properly.** On **Status → Connections**, a service that answers in under a millisecond, such as a download client on the same machine, used to chart as a flat line at zero. Latency is now measured finely enough to show it, and short times read with a decimal, like **0.4 ms** or **2.3 ms**. The request history on these charts starts fresh after this update.
- **Durations read the same way across the Status page.** The Connections charts, the recent requests list and the media import panel now all write times as **279 ms**, **1.7 s** or **2.5 min**.

## v1.51.0 — 2026-10-05

### Improved

- **Logs follow new lines, and stay put while you read.** The console and the systemd journal on **Status → System** now read oldest at the top, with new lines arriving at the bottom. They keep the newest line in view as lines arrive. Scroll up and they stay exactly where you are while new lines keep coming in below; a button counts them, and pressing it, pressing End, or scrolling back to the bottom follows again. Nothing is dropped while you read, so the console's **pause** button is gone.
- **Each Status subsystem opens its logs in the console.** A subsystem's **Technical logs** now shows its latest lines across the full width of the panel, with **Open in console** below them. The console then shows only that subsystem's lines; filter changes you make there last for that visit, and **Show all logs** returns to your own console filter.
- **The console has the sidebar.** The console now opens inside the app like any other page, with **Status** highlighted, so you can leave it from the sidebar or with Back on a keyboard or controller.

## v1.50.0 — 2026-10-04

### New

- **Give a manually added app a banner.** In **Apps → Manage**, the Manual tab of **Add app** and the edit form of a manual app now have a **Banner** field. Click **Choose image** and pick a JPEG, PNG or WebP up to 10 MB. A box in the card's shape appears over the image: drag it to choose what shows, and drag its corners to make it bigger or smaller. *How it will look* shows the card before you save. **Remove**, then **Save**, brings back the monogram. Steam games keep the art from their store page.

### Fixed

- **Saving your profile after picking a file it can't use no longer breaks the page.** If you chose a file of the wrong type or over the size limit, **Save** now saves your name and colour and leaves the picture as it was.

## v1.49.2 — 2026-10-03

### Improved

- **The Friends tab says what is missing.** With no relay it explains that friends appear once you join one and offers **Join a relay**; with a relay and no friends yet it points at the add-friend form and reminds you to have them add your key on the same relay. Once you have a friend the note is gone.

## v1.49.1 — 2026-10-03

### Improved

- **A weekly show's watchlist row shows the episode that just landed as well as the next one.** Above the next release, a quiet line reads **S02E03 · 3 days ago · Landed** for a week after an episode arrives, so you see both what came in and what is coming. A show whose only recent event is a landed episode still shows it as before.
- **Press In pursuit to see the download.** On the Watchlist tab, the **In pursuit** pill is now a button that switches to the Activity tab, where the download's row is.

## v1.49.0 — 2026-10-03

### New

- **Your watchlist is Incoming's first tab.** Every title you have listed, once, with its next release and status on the row — an episode's air date, a film's release, **Will grab**, **In pursuit**, **Landed**. It replaces the Coming up tab; Home's Coming up shelf is unchanged.
- **The Discovery page is now Social, and it is in the sidebar for everyone.** The Feed and the Friends tab live at **Social**. Nothing is shared or received until you join a relay, and the Feed says so until then, with **Join a relay** leading to Settings → Social. Take the page out of the sidebar with **Show Social in the sidebar** on that same page; it stays reachable at `/social`.
- **Stop ignoring a title from its page.** A title you ignored from the Feed shows **Stop ignoring** on its page, which forgets it so your friends' rows for it come back. Adding it to your watchlist still does the same.

### Improved

- **Search results no longer say Ignored.** Ignoring is about the Feed, not about downloads, so the label is gone from Incoming's results; the title's page still says the Feed is hiding it.

### Migration safety

- This release runs no database migration. The old **Discovery** switch under Settings → Preferences is no longer read; the Social page is shown by default, and the new switch is under Settings → Social.

## v1.48.1 — 2026-09-30

### New

- **A new pursuit stage, Grabbing.** When a release is chosen — by you, by an approved plan, or by a manual search — the pursuit reads **Grabbing** while it is sent to Prowlarr. It waits there while Prowlarr or your download client is unreachable and continues on its own when they return. If Prowlarr refuses the release, the pursuit searches for another one.

### Improved

- **Your choices survive a restart.** Approving a plan, picking a release, choosing a download from a manual search, the auto-select **Download** button, setting a title's watchlist level, and **Rematch** are now recorded the moment you act, and the work behind them finishes even if you close the page or Media Centaur restarts partway.
- **An interrupted import resumes by itself.** A file you confirmed in Review that was still importing when Media Centaur stopped is imported again within a few minutes or when the app starts, instead of coming back with "didn't finish — approve it again".
- **Approving a plan is instant.** The button no longer shows **Approving…**; the pursuit appears right away and its releases are sent to your download client in the background.
- **A refused manual pick stays on the page.** When Prowlarr refuses a release you picked from a manual search, the pursuit keeps your pick and searches for another release, instead of the pick disappearing with an error.
- **Background errors show on Status.** Background work that fails is now logged to the Console, and a failure that keeps happening appears on the Status page.

### Fixed

- **Excluding a release on a freshly solved plan now re-searches it.** A change made within a minute of the plan finishing was silently ignored and the plan stayed on *Planning*.
- **Re-arming a download soon after its last attempt now starts searching again.**
- **An automatic plan no longer waits on the board forever** when the message that would approve it was lost.
- **A title you remove from tracking stops being searched for,** even if the removal message was lost.
- **A deleted series stops being tracked** when nobody follows it, even if the deletion message was lost.
- **A listing that is no longer true is withdrawn from your friends' feeds,** even if the withdrawal was missed.
- **A Rematch can no longer leave files in no queue.** The title is released and its files return to Review together.
- **Refreshing a title's artwork always queues the new images,** and a downloaded image is always shown.
- **A drive that comes back online keeps its files,** even if the daily cleanup ran at the same moment.
- **Artwork refresh can be run again right after the last one finished.**

### Migration safety

- This release runs one migration: download targets gain a column that stores the release chosen for them. No existing rows or files are changed.

## v1.48.0 — 2026-09-29

### New

- **Undo a dismissal.** Files you dismiss in Review or Episode mapping are listed under **Dismissed** below the list, and **Restore** puts one back where it was. Before, a dismissed file was skipped on every scan and nothing listed it.
- **Yearly specials are placed by their year.** A TV file whose name gives no episode number but a year — `Show.Name.2025.1080p.mkv` — now waits in **Episode mapping**, which recommends the one episode the year identifies: by the year in the episode's title, or else the year it aired.

### Improved

- **Review asks which title; Episode mapping asks which episode.** A TV file whose name doesn't settle its episode — no episode number, or a season the show doesn't list — goes to Episode mapping after you confirm the series in Review. The episode list that v1.47.0 added to Review is gone; choosing an episode happens in one place.
- **Files matched automatically that couldn't be added keep their match** in Review, so **Approve** is there to retry them.
- **Review's counts all count files.** The chips beside *pending* used to count groups of files.

### Fixed

- **A file waiting in Episode mapping no longer comes back to Review after every restart.**
- **Approving a group can no longer stall other imports.** If one file in a group had no match, approving the group could stop every import queued after it, and those files stayed *Importing* until a restart. A group now needs one match for all its files before it can be approved, and says so when its files carry different matches.
- **A file that joins a group still importing can be acted on** instead of waiting behind *Importing*.
- **The Delete button no longer reads "Deleting…" while you approve.**
- **The Review badge updates after a restart** instead of keeping its old count until the next change.
- **A file already in your library never lingers in Review or Episode mapping.**
- **Deleting from Review and opening a show in Episode mapping no longer freeze the page** while the disk or TMDB answers.

### Migration safety

- This release runs migrations. The Episode mapping table is renamed and gains the year a file's name claims; Review's season and episode columns are renamed; Episode mapping rows already marked as placed are removed, since those files are in your library. No files on disk are touched.

## v1.47.0 — 2026-09-29

### New

- **Choose the episode in Review.** When you match a file to a TV series and its name doesn't say which episode it is — a yearly special, a single-file release — Review now shows an **Episode** list with every episode of the series, grouped by season. If the year in the file's name identifies one episode, that episode is already selected. **Approve** appears once the file has an episode.

### Improved

- **A confirmed file stays in Review until it is in your library.** After you approve a match, the file stays listed as **Importing** and leaves once it has been added. If it can't be added, it comes back marked **Not added**, with the reason and the match you chose, instead of disappearing.
- **Files that match on their own but can't be added now show up in Review** with the reason, instead of being searched for again on every restart.

### Fixed

- **Approved files no longer vanish.** Approving a TV match for a file whose name has no season and episode number removed it from Review, but it never appeared in your library and came back to Review after the next restart without your choice.
- **Episodes named with the release group first are recognised.** Files inside a release folder that are named like `group-show.name.s01e05.mkv` were read with the group as part of the show's name, found no match, and all went to Review.
- **Hyphenated titles keep their hyphen.** A file like `Show-Name.S01E02…` or `Movie-Title.2002…` was read as "Show" or "Movie" and matched the wrong title or nothing.
- **Starting a download from a search clears the search**, so Incoming's activity is visible again instead of hidden behind the old results.
- **What your friends did with a title shows in the app's own tooltip** on person cards and on the social glyphs.
- **The silver and gold social glyphs are smooth**; the grainy texture is gone.

### Migration safety

- This release runs no migrations.

## v1.46.0 — 2026-09-28

### New

- **Arrived movies leave your watchlist.** When a movie on your watchlist arrives in your library, it comes off the watchlist, and a listing your friends can see is withdrawn as though you had removed it yourself. Series stay on the watchlist, since they keep releasing. It is on by default; turn it off under Settings › Library › *Take arrived movies off your watchlist*. A movie you add to the watchlist after it is already in your library stays there.

### Migration safety

- This release runs no migrations.

## v1.45.0 — 2026-09-28

### Improved

- **Every expandable section works the same way.** Seasons, folder lists, technical logs, recent requests, a plan's seasons, grouped downloads, search results and Review's episode lists all open and close with one kind of control, and you can reach each one with the keyboard or a gamepad and open it with Enter or A.
- **One way to confirm.** Removing a media directory and refreshing the image cache now ask you to press the same button again (*Click again to remove*, *Click again to refresh all artwork*) instead of showing Confirm and Cancel, like every other two-press button. Anything else you do in between cancels it.
- **The console remembers your search.** The text you type in `/console`'s search box is still there after a reload, and Copy and Download hand over exactly the lines it shows.
- **Lighter typing.** The History search on the Incoming page, Review's title search, the ignore-rule field, the problem report's fields and the console's buffer slider now wait for a pause in your typing before they act, instead of working on every keystroke.
- **Quicker taps** on the Feed's *N new* button, on *Show all* under Coming up, and on dismissing the Settings setup banner.

### Fixed

- **Remapping a control no longer breaks Settings.** Pressing a key or gamepad button to rebind a control on Settings › Controls reloaded the page instead of saving the binding.
- **Review keeps a match's type.** Choosing one of several equally likely matches for a TV episode could save it as a movie, and changing the Movie/TV selector after a search could file a result under the wrong type.
- **Opened panels stay open.** A section you opened on the Status page, such as *Technical logs* or *Recent requests*, no longer snaps shut when new lines arrive.
- **A pressed button forgets itself when you move on.** *Dismiss all* on the Episode mapping page stayed armed when you picked another show, so the next press dismissed that show's files; buttons in Settings stayed armed after you left the section and came back.

### Migration safety

- This release runs no migrations.

## v1.44.0 — 2026-09-28

### New

- **See who did what, from the title's view.** A title your friends have reviewed, watched or want to watch shows a small dark capsule at the top right of its picture, holding a glyph for each: a heart, thumbs up or thumbs down for a verdict, a speech bubble for a review without one, an eye for watched, a bookmark for wants to watch. Press it to see who: every review — the person, their verdict, how long ago and their words — then a line such as *Nick, Sam and you watched this*. Press it again, click elsewhere or press Back to close it.
- **How many, at a glance.** Every glyph is drawn by how many of the people you know did that thing with the title: in outline for one, in silver for two, in gold for three or more. You count too. The same grading shows on the Friends tab, on watchlist rows and on search results on the Incoming page, so a title reads the same everywhere.

### Improved

- **Watchlist rows and search results** show those glyphs at the right of the row instead of named flags; hover one for the sentence (*Nick and Sam watched this*). A glyph appears when a friend did it — what you did alone is already shown by the title's own controls.
- **A title opened from a review** shows that review above the synopsis with the reviewer's picture and verdict.
- **The Review dialog** picks your verdict with a plain Dislike / Like / Love switch; press the chosen one again to clear it.
- **The heart is no longer pink.** Love is drawn like the other verdicts, so colour is left to the silver and gold grading.

### Migration safety

- This release runs no migrations.

## v1.43.0 — 2026-09-28

### New

- **Your colour.** Settings › Social › **Your profile** has a **Colour** row: eight colours to pick from, or drag the slider under them to any other. It is the colour of the circle beside your name, on Feed rows, on the Friends tab and beside your reviews, for every friend who sees you. A new profile starts on one of the eight at random; **Save** publishes it. Until you save, friends see you in the same blue as before.
- **Your colour for a friend.** The foot of a friend's opened card on the Friends tab has the same row, leading with **Theirs**, the colour they chose. Pick another and it is yours for them, for you only; press **Theirs** to go back.
- **Choose what shows of your picture.** Press **Choose picture** and the picture appears with a square over it; drag or resize the square to pick what shows, and **How it will look** beside it is your circle with that square. **Save** cuts it. Leave the square alone and you get the middle of the picture, as before.

### Improved

- **Your profile in two columns.** The card puts the picture on the left and your name and colour on the right, with **Save** below, instead of running down the card in one narrow column. Choosing a picture is a button, not a file box.
- **A phone photo is turned the way up you took it** before it is cut and published. Before this release a portrait photo could publish sideways. A picture already published is left as it is; choose it again to fix it.

### Migration safety

- This release runs three migrations on first start: two added columns (your colour on a profile, your colour for a friend) and the removal of a column the friends list has not used since v1.42.0. Nothing touches your files, your library, your watch history or your list; the update runs it automatically, nothing to do by hand.

### Relay note

- No relay upgrade is needed: a colour travels inside the profile that [social-relay](https://github.com/media-centaur/social-relay) v0.7.0 already carries, and an older Media Centaur simply ignores it.

## v1.42.0 — 2026-09-28

### New

- **Your profile: the name and the picture your friends see.** Settings › Social now opens on **Your profile**. Give the name friends see you under, up to 50 characters, and, if you like, a picture: one JPEG, PNG or WebP up to 10 MB, cropped to a centred square and saved at 256×256 with the file's own details (location, camera, time) left out. **Create profile** creates your identity; opening the section no longer does. **Save** publishes both to your relays; **Remove**, then **Save**, clears the picture. Friends see your name and picture on Feed rows, on the Friends tab and beside your reviews, unless they have typed a name for you themselves.
- **A friend's name is optional.** Add a friend by key alone and you see the name they publish; give a name and yours wins, for you only. A friend who has published nothing shows as **Unnamed** with a person glyph, never a made-up initial. Rename from the foot of their opened card on the Friends tab; clear the field to go back to the name they publish.
- **Show their picture.** Each friend's opened card has a switch to hide or show the picture they publish, for you only. Off, their initial stands in.

### Improved

- **One switch control across the app.** The Sharing rows in Settings, the tracking block on a title and the new switch on a friend's card are one control, so they look and behave alike with a mouse, a keyboard or a controller.

### Migration safety

- This release runs four migrations on first start: a table for profiles, the friends table rebuilt so a name can be empty, and two added columns (the picture's type, the per-friend switch). Nothing touches your files, your library, your watch history or your list; the update runs it automatically, nothing to do by hand. A friend added in the seconds between the migration and the restart shows as Unnamed until renamed.

### Relay note

- Profiles need [social-relay](https://github.com/media-centaur/social-relay) **v0.7.0 or later**. Until a relay is upgraded it refuses them (the relay row under Settings › Social shows *blocked: kind 12160 is not stored by this relay*) and Media Centaur sends yours again on its own once it is. Until you save a profile, friends see you under the name they typed for you, or as Unnamed.

## v1.41.0 — 2026-09-27

### New

- **Your friends sit beside the Feed.** A column on the right shows each person as their latest titles: the poster of everything they recently reviewed, watched or put on their watchlist, newest first, with a small icon above each poster for what they did — a heart, a thumbs up or thumbs down, or a speech bubble for a review, an eye for watched, a bookmark for wants to watch. When two or more friends did the same thing with the same title, that icon turns gold. You come first, then friends by who did something most recently; **All N friends** opens the Friends tab when more people share than fit. Press a person to open them on the Friends tab, or a poster to open that title.
- **The Friends tab is the same cards, larger.** Each person shows their five latest titles. Press a card to see every title as a line — what they did, and when — with the friend's key and **Remove friend** at the foot. Nothing on a card says what a person has chosen not to share.

### Improved

- **Every row on the Feed carries who did it.** A circle with the person's initial leads the row — yours is filled blue — so your own rows and each friend's are told apart without reading. The poster, who did what, the title and year, the review's words and how long ago sit beside it in one row, aligned to the top like every other list in the app.
- **The Feed shows twenty rows at a time.** **Show older** adds twenty more, up to sixty. Rows that arrive while you are scrolled down wait behind **N new** at the top of the column until you press it, so nothing moves under your eyes.
- **Discovery matches the other pages.** Its header sits where Library's does, its text is the size Home's is, and the Feed and Watchlist use the app's standard page width.

## v1.40.0 — 2026-09-25

### New

- **Skip Intro, Next Episode and the track menu come built in.** Media Centaur now starts mpv with these on every play; there is nothing to copy into `~/.config/mpv/` any more, and updates carry them along. Your own mpv configuration is untouched and still applies: `mpv.conf`, `input.conf`, your scripts and fonts all work as before, and your key bindings win over the built-in ones (`TAB` for the menu, `n` for night mode). To turn a feature off, create `~/.config/mpv/script-opts/media_centaur.conf` with `skip_intro=no`, `next_episode=no` or `track_menu=no`. **If you copied `skip-intro.lua`, `next-episode.lua` or `track-menu.lua` into `~/.config/mpv/scripts/` from an earlier version, delete them**, or each button appears twice; **Status → Playback** names them while they are present. See [Playback](https://github.com/media-centaur/media-centaur/wiki/Playback).
- **Your own reviews and listings appear in the Feed.** They sit in the timeline beside your friends', in action time, and an **Everyone / Friends / You** switch at the right of the tab strip narrows it. Your rows read the same as anyone else's, marked only by the word You; their toolbar offers List and Download, and withdrawing something you shared still happens in the entry's own view. The **You** scope is the quickest way to audit what you have shared.

### Improved

- **One switch control across the app.** The Feed's scope, the Library's type tabs and the time window on **Status → Connections** now use the same segmented control, so they look and behave alike, and entering one with a keyboard or controller lands on the option that is currently chosen.
- **The Feed is one list.** Rows sit in a single panel separated by hairlines, with the time in its own column, and the Discovery page uses the same wider column on every tab.

### Fixed

- **A film could resume partway through when it was meant to start over.** If your mpv key bindings used `quit-watch-later`, mpv's own saved position, audio and subtitle choice could override what Media Centaur asked for on the next play, and only once, so it was hard to pin down. Media Centaur now tells mpv to leave its watch-later files alone; position is saved by Media Centaur no matter how you quit.
- **The sentiment icon floated above the words** in the Feed and on Friends. It now sits in the line of text.

## v1.39.0 — 2026-09-24

### Improved

- **Controller bindings carry between browsers.** Browsers do not all describe a controller the same way — Chromium maps a known pad onto the standard layout itself, while Firefox on Linux often hands over the raw device instead. Media Centaur now translates both, so a binding you set on **Settings → Controls** in one browser still does the same thing in the other.

### Fixed

- **A gamepad's D-pad and Start button did nothing in Firefox.** Only the left stick and the face buttons responded, and clicking the left stick in started playback instead of Start. All four directions and Start now work, and an Xbox pad is named as one in the on-screen hints rather than falling back to generic button labels. If Firefox sees no controller at all, check [Keyboard and Gamepad](https://github.com/media-centaur/media-centaur/wiki/Keyboard-and-Gamepad) — a Firefox installed as a snap or flatpak needs permission to read input devices.
- **The panel behind a title's details sat in the wrong place in Firefox.** It is meant to rise into view as you scroll a title's page; instead it started fully raised and stayed there, over the artwork. It now rests where it belongs, and still rises on scroll in browsers that support it.

## v1.38.1 — 2026-09-23

### Fixed

- **Settings no longer piles up in a narrow window.** In a half-width window, or at a large interface scale, Settings rows broke their labels one word per line, a connection's name vanished behind its status, and the Download button's two choices spilled out of their pill. Each row now keeps its text readable and moves its control beneath the label when the two no longer fit side by side; a connection's status and its Test and Edit buttons drop to a second line together; a pill wider than the card wraps its choices inside the rail; and the key and pad bindings on **Controls** sit under their own label. Nothing changes at the widths that already worked.

## v1.38.0 — 2026-09-23

### New

- **Choose episodes.** On a series you don't have yet, the select beside **Download** offers **Choose episodes** alongside **Season 1** and **All seasons**. It opens the episode picker on Incoming with the mode you pressed Download with — *Manually select release* or *Auto-select best release* — and the picker's own Download performs that mode: under manual selection it opens the plan's board to steer, under auto-select it starts the search straight away. **Download more of this show** on a series you own opens the same picker under your default mode.
- **The picker's Download is a split button, like the title's.** Its main segment performs the mode you arrived with; the chevron beside it offers the other, so you can change your mind at the last step without going back.

### Improved

- **A started download takes you to Activity.** Starting a download switches Incoming to its **Activity** tab, where the download appears — right away if you are on the page, and the next time you open Incoming from the sidebar otherwise, until you pick another tab there. Approving a plan already landed there; every other way of starting a download now does too.
- **Clear selected.** The picker's button that empties the selection says what it does, in place of *None*.

### Fixed

- **A plan link Incoming could not read left the page with an invisible, stuck modal, or crashed it.** A link with an unknown mode, a bad type, or a plan id that is not one now closes the modal and says **Malformed plan link** instead.

## v1.37.0 — 2026-09-22

### Improved

- **Artwork follows your drives.** While the drive behind a media directory is offline — an unplugged USB drive, a network share that is down, or a drive that had not finished mounting when Media Centaur started — that directory's titles show a neutral block with the title's name in place of their posters and backdrops, on Home, in the Library and on a title's page, and their Play button is hidden. When the drive mounts, the artwork and Play come back on their own within a couple of seconds, on every open page, without a reload. The Home hero never picks a title whose drive is offline.

### Fixed

- **Home showed placeholders for every poster after starting up before a drive had mounted, and never recovered.** The page asked for its artwork moments before the drive finished mounting, and the empty answer stuck for as long as the page stayed open. Artwork is now only requested once the drive holding it is available, so a page cannot get stuck this way.
- **A poster whose file had gone missing from the image cache showed as a broken image.** It now shows the same placeholder as a title without artwork, the Library tile on the Status page counts it as missing artwork, and **Settings → Maintenance → Refresh image cache** re-downloads it.
- **A Dolby Vision file named with "DoVi" showed as HDR10 on the title's page, and its dynamic-range chip was not highlighted.** Both spellings are now read as Dolby Vision, and the chip is tinted like the other quality chips.

## v1.36.0 — 2026-09-22

### Improved

- **A pursuit now tells you when a release has been handed to your download client but hasn't started yet.** It reads **Grabbed** for the short gap between Prowlarr accepting the release and your client showing it in its queue — usually seconds. Prowlarr reports whether it managed to hand a release over, not whether the download began, which is why the two are separate stages.
- **A grab your download client never picked up says so.** If a release is still missing from the client's queue half an hour after a successful hand-off, the pursuit reads **Not at your client** instead of sitting there looking finished. Change target to try a different release. A client that isn't answering is never blamed for this — the pursuit waits instead.
- **Downloads are noticed within seconds instead of up to fifteen minutes.** Media Centaur now watches your download client's queue on the client's own schedule, so a download that starts and finishes quickly is still seen, its timeline records when it started, and the file it produced is linked to the pursuit straight away.
- **Media Centaur asks your download client for a fresh queue the moment it grabs something**, rather than waiting out its usual check.
- **A pursuit that downloads several releases at once now records each of them.** Previously only one of a multi-episode pursuit's downloads appeared in its timeline; a season pack, which is one download covering many episodes, still records once.

### Fixed

- **A pursuit flashed "Downloaded — Finished downloading" the instant it grabbed a release, before anything had downloaded.** It no longer claims a download finished on the strength of the release not being in your client's queue — it says that only about a release it watched at your client and then saw leave.
- **A grab that was accepted but never reached your download client claimed to have finished, permanently.** Those pursuits now read **Not at your client** and offer a way out.
- **Tracking a film with more than one US release date of the same kind failed outright.** TMDB repeats a release type for re-releases, staggered platform rollouts and edition-specific disc dates; the earliest entry of each type is now used, which is the date that format became available.

### Migration safety

- This release runs one migration on first start. It moves what Media Centaur records about a download from the pursuit onto the specific release being downloaded, and adds the moment each download was first seen at your client. In-flight downloads carry over — nothing restarts and nothing is re-grabbed. It doesn't touch your files, your library, your watch history or your list; the update runs it automatically, nothing to do by hand.

## v1.35.0 — 2026-09-21

### New

- **Status → Connections shows what Media Centaur has been asking of other servers.** Open the Connections drill-in and there is one chart per server — TMDB, its image servers, Prowlarr, your download clients, relays — with what went out, what came from cache, what failed and how long each request took, over the last five minutes up to the last month. The charts refresh every ten seconds while you are looking. The history is written to a small file beside the database once a minute, so it survives a restart.
- **Refresh from TMDB on any title.** A title's Manage view, and the tracking card on the watchlist, has a button that asks TMDB about the title's dates and details right now. Use it when you know something changed and don't want to wait for the next scheduled check.

### Improved

- **TMDB is asked only when something about a title can still change.** Media Centaur now keeps one copy of what TMDB last said about each title it cares about — everything in your library, on your list, tracked, or being downloaded — and checks back the day after the title's next release date, or once a week while its dates are still unsettled. A film that has reached its home release, or a show that has ended, is never asked about again. Before this, every tracked title was reloaded four times a day for as long as you tracked it.
- **Title pages, download plans and season pickers open from the stored copy.** A title you have seen before no longer waits on TMDB to open, to plan a download or to list its seasons; only a title Media Centaur has never met costs one request.
- **Your library follows TMDB on its own.** When TMDB's answer about a title changes, the library's copy is brought up to date: an episode imported while it was still "TBA" takes its real name and air date once announced, a show that ends is marked ended, a season's episode list gains the episodes that were added. Tracked shows' calendars are rebuilt from the same copy, so the two never disagree.
- **Cast and crew are fetched once, when a title is imported.** They no longer need a separate refresh.
- **Settings → Release tracking loses the *Refresh interval* setting.** Each title now has its own schedule; there is nothing to tune.
- **Settings → Maintenance loses three buttons it no longer needs** — *Refresh movie credits*, *Refresh series credits* and *Refresh episode lists*. Credits arrive at import; episode lists and details follow TMDB automatically; *Refresh from TMDB* on a title asks now.
- **Status → Metadata lists what is kept.** Its Data retention section names the stored TMDB details and the artwork cache: both are removed seven days after their last fetch or use, once nothing refers to the title — not your library, your list, a tracked title, a download in progress or a friend's activity.

### Fixed

- **A title searched twice with different capitalisation or spacing cost two requests to TMDB.** It is one now.

### Migration safety

- This release runs three migrations on first start. Two new tables hold the stored TMDB details. Eight columns that copied TMDB facts onto tracked titles are dropped, along with the two refresh-interval settings. The watchlist's embedded copy of each title is dropped. None of it touches your files, your watch history, your list or your tracked titles; the update runs it automatically, nothing to do by hand.
- After the update, Media Centaur fetches each title's details from TMDB once — about fifty titles every quarter of an hour, starting a minute after the first start — so a large library takes a few hours to fill in. Everything already in your library keeps its details meanwhile; a watchlist entry may show without its name or poster for a moment until its copy lands, and opening the list fetches it at once.

## v1.34.0 — 2026-09-18

### Fixed

- **"Download more of this show" is gone once you have the whole show.** The link at the end of a series' season list used to be there for every series, including ones you hold every episode of. It now shows only while something is still missing: an episode that has aired but has no file, or a season the library holds none of. An episode that hasn't aired yet doesn't count as missing, and a series with no TMDB match still shows the link, because there's no season count to check against.

## v1.33.0 — 2026-09-18

### New

- **Media Centaur stops asking a service that can't answer — and starts again the moment it can.** When Prowlarr is unreachable, when Prowlarr can't hand a release to your download client, or when TMDB is down, searches, downloads, release tracking, metadata refreshes and artwork now wait instead of retrying into the dark. Nothing counts against a pursuit's attempts while it waits, and everything held resumes within a minute of Prowlarr answering again, or five minutes for TMDB. Your download clients are on your own network and cost nothing to ask, so those keep being polled as before.
- **The Status page says which service is down, and since when.** The **Connections** tile's last column reads *Down since 14:32* for a service being held, and the tile carries a warning naming the problem — unreachable, rejected API key, or rate-limiting us. The warning stays up for as long as the outage does.
- **The Heads-up glyph on Incoming names download-client problems.** Three cases, each with what to do about it: the client rejected your credentials, the app can't reach it, or Prowlarr can't hand releases to it.

### Improved

- **Downloads search the scope that fits.** A plan for one missing episode now searches for that episode, not for the whole season or series; it widens only to *offer* you a pack, never to grab one on its own. An episode that exists as its own release now costs one search instead of several.
- **Tracked shows get the same check.** A weekly episode could previously pull down a whole season pack on its own. Media Centaur now records how many episodes each season has and judges whether a pack fits before grabbing it. Tracked shows fill this in on their next metadata refresh; until then they plan exactly as they did before.
- **A pursuit that can only find a pack asks before giving up.** The alternatives on a pursuit's card are built the same way the plan board builds them now, so a pack containing your episode is offered rather than the pursuit quietly running out of attempts. A tracking plan with nothing but a pack to offer also stays on the board for you to decide on, instead of being discarded.
- **Quieter logs while a download client is down.** One line when it stops answering and one when it comes back, rather than two every ten seconds for as long as it lasts.

### Fixed

- **A rejected SABnzbd key reads as a rejected key.** SABnzbd answers a bad key — or a request from a host it doesn't whitelist — in a form Media Centaur graded as "unreachable", which sent you looking for the wrong problem.
- **The Search attempts setting is honoured.** **Settings → Acquisition** let you change how many times a pursuit retries, but every pursuit used the built-in 12 regardless. Your setting now applies, including to pursuits already running.
- **A grab that fails because your download client is down no longer blames the release.** It is treated as the outage it is: the release is kept, no attempt is spent on it, and the pursuit says what it is waiting for.
- **When picking a release fails, the message says why.** "Could not pick that alternative." now names the reason — that Prowlarr could not hand it to your download client, that Prowlarr could not be reached, or that the release is no longer in the search results.
- **A search-provider problem stays on the Status page while it lasts.** The warning used to clear itself after fifteen minutes with nobody searching, so an outage lasting days could read as nothing wrong.
- **Opening a release decision no longer runs its searches twice.** Every search in the alternatives list fired a second time within a second of the modal opening.

## v1.32.1 — 2026-09-17

### New

- **Drop a single episode from a download plan.** Click an episode cell on the plan board and the planner stops trying to cover it; click it again to put it back. A dropped episode is struck through and no longer counts toward what the plan wants, so the rest can re-solve without it.
- **Reconnect on the systemd journal.** **Status → System** reads the journal only while the section is open, and the reader can stop when the service restarts underneath it. **Reconnect** starts it again without closing the page.

### Fixed

- **A download started from a missing episode now searches for that episode, not the whole series.** The modal's **Search query** line showed the series title, and picking an alternative searched the series too. Release cards also show the download status of an episode you are already chasing, where before the card sat blank while its download ran.
- **Cancelling a single download now closes the release attempt it belonged to.** The download was removed from your client, but the pursuit went on waiting for that attempt until its retries ran out. It is closed immediately now. Cancelling one download still doesn't end the pursuit — the pursuit's own **Cancel** does that.
- **The pipeline's slot counts on Status were wrong for half its stages.** **Status → Media import** showed every stage against the same number of slots, but fetching metadata and ingesting run narrower than parsing and searching. Those two read as `3/10` when their real ceiling is 5, and could never show as saturated even when full.

## v1.32.0 — 2026-09-17

### New

- **Each subsystem on the Status page now shows its own recent log lines.** Open a subsystem and the **Technical logs** section holds what that part of the app has actually been doing — file watching, media import, downloads, and so on. It used to show only the log lines attached to an open error, which meant it was empty whenever nothing was wrong. The section is now absent rather than empty when there is nothing to show.
- **The systemd journal is on Status → System.** The same log the service writes to disk, in the place the rest of the system health lives. It only starts reading while you have the section open.

### Improved

- **Log history is kept per subsystem.** Each part of the app keeps its own recent lines, so a busy import no longer pushes everything else out. Quiet subsystems now hold hours to days of history where they previously held minutes.
- **The pop-down console is gone.** The backtick key no longer opens a drawer. Per-subsystem logs on the Status page cover the common case; the full log view with filtering still lives at `/console`, which you reach by typing the address. Its keyboard binding has been removed from **Settings → Controls**.
- **If you had changed the console buffer size, it resets.** The setting now counts lines per subsystem rather than in total, and it is set on the `/console` page.

### Fixed

- **Copy, download, and search work on the `/console` page.** All three silently did nothing there — they were wired to the pop-down drawer only.
- **Extras folder names you change are honoured everywhere.** Adding your own folder name under **Settings → Media Import → Extras folder names**, or removing one of the defaults, only took effect while a file was being identified. Two later steps — the import itself, and re-queueing a file for review after a re-match — fell back to a built-in list you can't edit, so the same file could count as a bonus feature at one step and a title at another.
- **Re-matching a show whose files were already imported works again.** A queue row is removed once its import finishes, but if that signal was missed the row stayed behind invisibly — and because a file has at most one row, re-matching it landed on the leftover instead of opening a fresh review. The file left your library and never appeared in the Review Queue. Leftovers are now cleared on startup, so this heals itself on first run.
- **Re-matching a file you marked unidentifiable puts it back in the queue.** Marking a file unidentifiable stops everything automatic from reconsidering it — the watcher, scans, recovery — but re-matching its title is you asking to decide again, so the file returns to the Review Queue. It is currently the only way to undo that mark.
- **`Samples` folders are ignored by default.** `Sample` already was. A folder named `Samples` was scanned, and the short encode clip inside it went to the Review Queue with nothing to match against. Both spellings are now default ignore rules — if you had added `Samples` under **Ignore rules** yourself, nothing changes for you.

## v1.31.0 — 2026-09-15

### Improved

- **One card for both kinds of ignore rule.** **Settings → Library → Ignore rules** now holds both: **By path** for a folder and everything under it, **By folder name** for a name wherever it appears. They used to be two cards in two different sections, each pointing at the other. Folder names moved here from Media Import, which keeps Extras folder names.

### Fixed

- **An ignored folder stays ignored.** Excluding a folder used to stop future scans only: anything Media Centaur had already recorded from it stayed in the Review Queue and was re-checked against TMDB on every restart. Screen recordings and game captures sitting in a media directory could cost a dozen failed lookups on every start, for files you had already told it to ignore. Adding a rule now clears what was recorded under it, Review Queue entries included. Your files on disk are untouched, and anything left over from before clears itself the first time you start this version.
- **Dismissing a file now costs nothing.** **Dismiss** in the Review Queue is your decision that a file is not library content, but Media Centaur kept re-reading its name and asking TMDB about it on every scan and restart — then discarding the answer, because a dismissed file can't re-enter the queue. It now stops before any of that. The Console (`` ` ``) names the files it skipped and why, which is the one place a dismissal is visible.
- **Ignoring a folder you have already imported from is refused.** It tells you how many files are involved and asks you to remove those titles from your library first. Before, those entries stopped being seen by the scan and were cleaned up as missing once the absence window elapsed — for files still sitting on disk. A path outside every media directory is refused too; adding one did nothing.
- **A folder-name rule takes effect immediately.** Adding or removing one left live file detection working from the old list until the next restart. Only the path-based rules refreshed.
- **Bonus features no longer look lost on every restart.** Extras were re-checked at each start as though they had never been imported.

## v1.30.0 — 2026-09-15

### Improved

- **A title opens the same way everywhere.** One detail view serves every film and show — on Home, Library, Discovery and Incoming alike — and what it shows follows what Media Centaur knows: a title in your library shows **Play**, its seasons, Cast and Manage wherever you open it, Discovery and Incoming included; a title you don't own shows **Download** (or its download's state) on Home and Library too, where a link can open it. The **In library** link between the two views is gone, and so is the empty tracking box an owned title showed before it was on your list. The bookmark, **Review**, a friend's note and the release dates card appear on either.
- **Links to a title work on every page.** The address carries the open title as `?title=movie-<id>` or `?title=tv_series-<id>` on Home and Library now as well; a link naming a friend's activity shows their words on any page. A title without a TMDB match keeps its page at `?entity=<id>`. Old `?selected=` links to Home and Library no longer open a title.
- **A collection is its films.** Opening a collection opens the film you'd continue with, on that film's own address; picking another poster moves to that film and keeps the view you were on (Cast stays Cast). The collection-wide tracking switches are gone — they wrote a record nothing read; a film's own switches act on that film.
- **The console says where TMDB data came from.** A TMDB line now ends in *from cache*, *from TMDB*, or *revalidated with TMDB*, so you can see which lookups actually cost a request. Before, every lookup read the same whether or not anything was fetched, and a request that failed still reported as a fetch.

### Fixed

- **A title's description is no longer cut short.** The synopsis runs the full width of the title view instead of a narrow column beside the buttons, so a description that used to break off mid-sentence now fits.
- **"Lower quality accepted" appears once.** For a title in your library the note lives behind the cog with the rest of that title's settings; it was showing above the episode list as well.

This release runs one migration on first start, clearing watchlist and tracking rows that the old collection-wide switches wrote against a collection instead of a film. Nothing read them, and a film that happens to share a collection's TMDB number is kept. Your files, your other watchlist entries and your watch history are untouched.

## v1.29.0 — 2026-09-14

### Improved

- **Removing a title from your watchlist keeps its page open.** The bookmark still takes a title off your list in one press, and the title's page now stays where it was — outline bookmark, switches gone — so a second press puts it back. Before, a title only you had listed closed as soon as you removed it.
- **A link opens any title.** On Discovery and Incoming the address carries the open title as `?title=movie-<id>` or `?title=tv_series-<id>` with TMDB's id, and such a link now opens any TMDB title — one on no list and not in your library included — on any Media Centaur with a TMDB API key. Without a key, or for an id TMDB does not have, the page says so.

### Fixed

- **Friends' pennants on Incoming.** A title opened from Coming up now shows what your friends did with it, as the watchlist's titles already did.

## v1.28.0 — 2026-09-14

### Improved

- **Tracking a watchlist title is two switches.** Beside a listed title's release dates, **Notify you via Coming up** keeps its calendar so its dates show on Coming up, and **Auto-grab** plans each release when it drops. The seven-way strip (Ignore · Off · List · Follow · Ask · Grab · Default) is gone: the bookmark beside Download is the whole of on-or-off-the-list, and removes a title at any point; Ignore stays on the Feed card. A movie that is already out shows only Auto-grab, and a movie in your library shows neither.
- **A title's release dates, plainly.** The title view's release timeline is replaced by what TMDB knows: a movie's theaters, digital and disc dates — shown as soon as they are known, even before the title is on your list — or a series' next episodes, with a word beside the one that will download or is downloading.
- **One rule for asking first.** Whether an auto-grab downloads without asking or waits for your approval is now your Download button default under Settings → Acquisition, the same choice a manual download uses. The separate **When a release appears** setting is gone. Titles that were set to Ask or Grab are now Auto-grab; titles that followed the global setting are Auto-grab, or Notify you via Coming up only if that setting was *Notify only*.
- **One tooltip.** Icon buttons now show the same glass label the collapsed sidebar uses, instead of the browser's own tooltip. It appears on hover, or on focus when you steer by keyboard or gamepad. The bookmark's reads *Toggle on watchlist*.
- **No more Recent activity** under a title. The release dates say what is coming; the log of calendar changes is no longer kept, and its "Tracking activity log" retention row is gone.

### Fixed

- **A wrapped genres list no longer strands its dot.** When a title's genres wrap to a second line, the separator stays with the genre it belongs to.

This release runs two migrations on first start: one folds each tracked title's old Ask or Default setting into the two switches, the other drops the calendar activity log. Neither touches your files or your watchlist.

## v1.27.0 — 2026-09-14

### New

- **A download plan that finds nothing tells you why, from the calendar.** When a movie has no release to find, the plan's verdict now reads TMDB's release dates instead of the search: *Not out yet — in theaters from Oct 3*, or *In theaters since Aug 21 — digital release Oct 14* (or *on disc*, or that TMDB has no home release date yet). The search receipts stay beneath it, and **Search again** and **Show them anyway** stay where they were.
- **Add to watchlist from an empty plan.** When a plan found nothing at all, its footer offers **Add to watchlist** in the spot Approve would take. One press lists the title; the footer then reads *On your watchlist*. Follow — so the release shows under Coming up when it lands — is on the watchlist and the title's own view, as before.

### Fixed

- **Marking an item unwatched starts it over.** An episode or movie that had run to the end and was then marked unwatched kept its position at the last second, so it showed as in progress at 100%, lost its spoiler-free blur, and Play resumed at the end and rolled straight into the next episode. It now goes back to the start.

## v1.26.0 — 2026-09-13

### New

- **Settings shows what you've set up instead of the forms you set it up with.** On Settings → Acquisition, Prowlarr and each download client are one row each: whether it's connected and when it was last tested, the address (a link to that service's own page), and which credential is stored. **Edit** opens the form under the row; **Set up** does the same for a connection you haven't configured. Cancel or Esc closes it unchanged, **Save** stores what you typed, and **Save and test** stores it and tests it — if the test fails the form stays open with your values. TMDB and each Social relay use the same row.
- **Test from the row.** **Test** on a connected row re-runs the connection test on what's stored, with no form to open, and the row's dot and state follow the result.
- **Detect from Prowlarr lands on the rows.** It sits on the Download clients card and marks each client Prowlarr knows as *Detected from Prowlarr, not saved*; **Review** opens the form pre-filled so you can add the password or API key and check the address, **Dismiss** drops it.
- **Remove a download client.** A client's form has **Remove client**, which empties that slot.

### Improved

- **Every setting saves the moment you change it.** Toggles, the new pick-one pills, the −/+ steppers, the selects, and text fields (which commit when you press Enter or leave the field) all persist on the act. The only Save button left is the one inside a connection's form.
- **Auto-acquisition is two quality choices.** **Highest resolution** (4K or 1080p) and **Within a resolution** (best fidelity or save space). The best release available at the time is taken right away and nothing found at the highest resolution falls back to 1080p. The *4K patience* wait and the *Minimum quality* setting are gone: a release grabbed at 1080p is not replaced when a 4K one appears later. Below 1080p a release is still taken only when you've accepted lower quality for that title.
- **The Download button and Auto-acquisition cards stay on the page** while Prowlarr isn't ready, and say what they're waiting for, instead of disappearing.
- **One look for every section.** Each section opens with its name and one line about it; every card carries a small uppercase title; numbers step along a ladder (cleanup windows, auto-approve threshold, mpv timeout, the update-check interval, release-date refresh), two- or three-way choices are pills, and the Language section's five audio and subtitle selects each save on their own.
- **Folder names and excluded directories are lists.** Under Media Import, extras and ignored folder names are rows you add to and remove from one at a time, the way excluded directories already worked under Library. Excluded directories keep their live checks (absolute, exists, not already listed).
- **Social is three cards.** Your identity, Relays and Sharing. Each relay row has its own dot: green while connected or synced, red when not connected or rejected. The gamepad glyph picker on Controls is a pill, and each binding category is its own card.

### Fixed

- **A connection test run from the setup tour now counts.** Before, the tour's test lit the tour's own indicator but the app didn't treat the integration as ready until you also pressed *Test connection* under Settings. Both now go through the same place, so passing the tour is enough.

### Migration safety

- This release runs a data migration: the retired auto-acquisition settings (*Minimum quality*, *4K patience*) are removed from the settings table, and a title's stored download preferences keep only the *lower quality accepted* flag. The update runs it automatically, nothing to do by hand.

## v1.25.0 — 2026-09-13

### New

- **Download an episode you're missing by clicking it.** In a series' episode list, an episode you have no file for shows as a dim row. If it has aired, clicking it looks for that one episode and downloads it, using whichever planning mode you've set under Settings → Acquisition. While something is fetching it the row reads **Downloading** and can't be clicked again; stop that download and it goes back to being a gap you can click, and when the file lands it becomes an ordinary row you can play.
- **Download more of this show.** A link at the end of the season list opens the search picker for the whole series, with the seasons you already own greyed out. Seasons you don't have at all never appear in the episode list, so this is how you pick up a back catalogue or the next season.
- **Refresh episode lists.** Settings → Maintenance asks TMDB which episodes each season contains and stores the answer. This release replaces the stored episode *count* with that list, so **every season starts empty and you should run this once after updating** — until you do, missing episodes don't show as gaps and Status → Library reports no incomplete seasons. It only checks seasons you don't already have in full, and it's safe to re-run.

### Improved

- **An episode that hasn't aired no longer looks like a hole in the season.** Before, any episode number TMDB knew about that you had no file for became the same dim placeholder, whether it had been broadcast or not. Now an episode still to come carries its air date, and a dim row means one you can actually go and get.
- **Missing episodes show their title.** A gap that opened in the last fortnight also says when it aired — "aired 3d ago", which is usually why you don't have it yet. Older gaps show no date: on a series that finished decades ago it told you nothing.
- **Status → Library counts incomplete seasons accurately.** It used to count series with a hole in the middle of a season, which missed a season that simply stops early and couldn't tell a missing episode from one that hasn't been broadcast. It now counts seasons holding an episode that aired and that you don't have. Expect the number to change.
- **"Lower quality accepted" moved behind the gear.** The note and its **Reset** now sit in a title's Manage sheet, above the file list, instead of under the episode list. It's a setting you clear once, not something to read past on the way to the episodes.

## v1.24.1 — 2026-09-13

### Improved

- **The review box is ready to type in.** Pressing **Review** on a title now opens the modal with the cursor already in the text box, so you can start writing without clicking into it first. Keyboard and gamepad navigation is unchanged — the cursor stays where you left it and the box is reached the usual way.

## v1.24.0 — 2026-09-13

### New

- **Download opens the plan for you to pick the release.** On a title you don't own yet — the title view on Discovery and Incoming, and the Feed's Download — pressing **Download** now creates the plan and takes you straight to its board on Incoming, where you watch the search, swap releases, exclude episodes and approve. Before, a clean result started downloading with nobody looking. The chevron beside the button offers the other choice for this one download: **Auto-select best release**.
- **Default planning mode.** Settings → Acquisition → **Download button** sets what the button does: *Manually select release* (the default) or *Auto-select best release*, which restores the one-click behaviour — a clean plan starts on its own and anything that needs a decision parks on Incoming. The button's menu always carries the other mode.
- **Season 1 or all seasons, as a select.** On a series, the select beside **Download** chooses **Season 1** or **All seasons** for the download; it replaces the old *Download all* menu entry.

### Improved

- **Esc / B closes a menu and puts you back on the control that opened it.** The Download menu, the scope select and the library **Sort** menu all behave the same with a keyboard or gamepad: **Enter** / A opens, **Down** enters the list, **Up** returns, and **Esc** / B closes the menu and lands on its button. A second **Esc** / B on a title view closes the view.
- **The library Sort menu is the same dropdown as everywhere else.** One look and one set of keys for every dropdown in the app.

## v1.23.0 — 2026-09-12

### New

- **Review a title for your friends.** *Recommend* is now *Review*: the pencil beside the bookmark on a title's page, in the library and on the title view. Give a verdict — **Dislike**, **Like** or **Love** — write what you thought, do both, or neither. None of it is required: press a chosen verdict again to clear it, and **Send** works with nothing chosen. Your friends see the verdict and your words on the Feed, on your card under **Discovery → Friends**, and as a pennant on the title wherever it appears.
- **A thumbs down is something you can say.** A recommendation could only be *Like* or *Love*. A review can be a *Dislike* too, or no verdict at all with just your words.

### Improved

- **The Feed shows every verdict.** A liked title used to show nothing on its first line. Now a thumbs down, a thumbs up or a heart follows *reviewed* whenever the review gives a verdict, and only a review without one shows nothing. The friend's words are the third line, as the note was.
- **Pennants fly six flags.** Love, like, dislike, *reviewed* (a speech bubble, for a review with no verdict), watched and wants to watch, in that order, on every surface a title appears on. Hover one for the sentence — *Nick dislikes this*, *Nick reviewed this*.
- **The Friends tab says *Reviewed*.** A friend's card has a **Reviewed** shelf in place of *Recommended*, the verdict beside each title, and its presence line reads *reviewed Sample Movie · 3d ago*. Your own card's delete option reads **Delete review**.

### Migration safety

- This release runs a data migration: every recommendation stored on this machine — yours and your friends' — is removed. A review is a new kind of message that a recommendation cannot be turned into, since a friend's is signed by them, so recommendations do not carry over; review the titles again and they reappear for everyone. In the activity table the *note* column becomes *text* and the sentiment column becomes optional. The update runs all of it automatically, nothing to do by hand.

### Relay note

- Reviews need [social-relay](https://github.com/media-centaur/social-relay) **v0.6.0 or later**. Until a relay is upgraded it refuses them (the relay row under Settings › Social shows *blocked: kind 32164 is not stored by this relay*) and Media Centaur sends them again on its own once it is.

## v1.22.1 — 2026-09-11

### Fixed

- **A tracked film is no longer re-downloaded every day when another film shares its name.** Two different films can carry the same title — one tracked title on this machine was downloaded five days running, 6.2 GB, because the automatic search matched a different film of the same name and the tracked one never arrived. Automatic downloads now check a release against the film's IMDb id and release year before grabbing it, so a same-named film from another year is turned down.
- **A download that brings back the wrong title goes to Review instead of into your library.** Until now the importer worked out what a finished download was purely from its filename, with no reference to what had been asked for. When those two disagree the file waits in Review for you to decide, rather than being filed as something it is not.
- **A release that has already been downloaded for a title you are still waiting on is not downloaded again.** Previously only a download that had *failed* was remembered. One that finished but did not deliver the title could be picked again on the next search.

### Migration safety

- Adds a release year to each tracked title, which the automatic search uses to tell same-named films apart. It fills in from TMDB the next time each title refreshes — nothing to do by hand, and nothing changes in what you already have.

## v1.22.0 — 2026-09-11

### New

- **The bookmark next to Download puts a title on your watchlist.** Open any title — from a search result, the Feed, a friend's card, or its page in the library — and press the bookmark. It is outlined while the title is not on your list and filled once it is; the same bookmark now sits in the library's row of controls. Press it again while the title is still at **List** to take it off.
- **The tracking controls appear once a title is on your list.** Listing a title and following its releases are two acts, in that order: until you have bookmarked a title, its view offers nothing above **List**. Once it is on the list, the Tracking control (Ignore · Off · List · Follow · Ask · Grab · Default) shows below the details, exactly as before. From **Follow** up, the bookmark is a marker and **Off** on the tracking controls is the way off, because it also deletes the release calendar and says so.
- **Recommend is an icon.** On the title view, Recommend is the paper plane beside the bookmark, as it already was in the library.

### Improved

- **A download never changes a title's tracking.** Four controls that did are gone: **Download all and track** in the download menu, **Watch for releases** / **Watch for release** on the episode picker and the movie confirmation, **Also grab future episodes** on the episode picker, and **Track these** on a plan's missing episodes. Downloading takes what has aired and says nothing about what is still to come; new episodes are the Tracking control's business, on your watchlist. A show set to **Ask** or higher there already wants every episode it is missing, so nothing is lost.
- **The in-app guide's watchlist and release-tracking pages describe the current controls.** They still described the older world where owned series were followed on their own and Off was remembered.

### Fixed

- **The library's bookmark no longer removes a title you are tracking.** It promised to be a marker from **Follow** up, but a click still took the title off the list and deleted its calendar. It is a marker now; **Off** on the tracking controls is the only way off.

### Migration safety

- Drops two columns nothing reads any more: a download plan's *grab future* flag and a want's *provenance* label. Existing plans and wants are unaffected — a want opened from a plan's missing episodes stays a want. The update runs it automatically, nothing to do by hand.

## v1.21.0 — 2026-09-11

### New

- **The Feed replaces the Recommendations tab.** **Discovery → Feed** is what your friends did, newest first: every recommendation and every title a friend put on their watchlist, one entry each. An entry reads *Nick recommended · 2h ago* or *Cleo wants to watch · 12m ago*, then the title and its year beside the poster, then the friend's note when there is one — nothing else. Two friends on one title are two entries; nothing is grouped and nothing moves once it has landed. Past the newest fifty, **Show older** shows the next fifty.
- **Verbs on hover.** Hover an entry for **List** (puts the title on your watchlist, keeping who it came from; reads **Listed** while it is there, **Following** once you track it), **Download** (the one-click download; reads **Downloading** or **In library** when that is the case) and **Ignore** (removes every entry for the title, with **Undo**). Click anywhere else to open the title.
- **Friends see what you want to watch.** Turn on **Share your watchlist** under **Settings → Social → Sharing** and the first time a title reaches **List** on its tracking control your friends get a *wants to watch* entry. Dropping the title back to **Off** or **Ignore** withdraws it, whether or not the toggle is still on. This replaces **Share what you track**: tracking a title's releases is your own business now and tells nobody.

### Improved

- **The Friends tab says *wants to watch*.** A friend's card has a **Wants to watch** shelf in place of *Tracking*, the pennant on a title flies a bookmark instead of a bell, and the card's presence line reads *wants to watch Sample Show · 1w ago*.
- **Times past a week read in weeks.** *2w ago* rather than *14d ago*, everywhere a relative time shows.

### Fixed

- **Activity from someone you removed stays off every list.** A removed friend's recommendations no longer surface under a placeholder name.

This release runs a data migration: tracking activities your friends sent under the old scheme are removed (they are replaced by listings as friends update), and the old **Share what you track** setting is cleared — **Share your watchlist** starts off. Listings need social-relay v0.5.0 or later; an older relay refuses them until it is upgraded and Media Centaur sends them again on its own once it is.

## v1.20.1 — 2026-09-10

### Fixed

- **Discovery shows the artwork for what you and your friends share.** Most titles on the **Friends** and **Recommendations** tabs painted an empty grey card with the name tucked in the corner instead of a poster — including titles sitting in your own library with artwork already downloaded. Every card now finds its poster: the library's own copy when you have the title, and a fresh download from TMDB when you don't.

## v1.20.0 — 2026-09-10

### Fixed

- **The friend pennant on a title's page reaches the edge.** The pennant that says a friend liked, loved, watched or is tracking a title used to stop short of the page's right edge, sitting inside the artwork instead of flying from the border. It now hoists from the edge itself, just below the corner.

## v1.19.0 — 2026-09-10

### New

- **Ignore a recommendation.** A friend's pick you are not interested in used to sit on the Recommendations tab for good. Hover its row and click **Ignore** at the end of its first line — with a controller, press Right from the row, then A — and the row leaves; a toast offers **Undo** for a few seconds. An ignored title stays off the tab whoever recommends it next. It still shows on the Friends tab and in search results, marked *Ignored*.
- **Ignore is a setting on the tracking control.** The control on a title's page now reads **Ignore · Off · List · Follow · Ask · Grab · Default**. *Ignore* keeps friends' recommendations of the title off the Recommendations tab and nothing more; *Off* still means the title is not on your list at all. Setting a title to *List* or above brings it back.

## v1.18.0 — 2026-09-09

### New

- **Recommend a title you don't own.** Recommending used to need the title to be in your library, which ruled out most of what you would actually press on a friend. Any title carries it now — a search result, something a friend sent you, anything on your list — through **Recommend** on the title's page, beside Download. The **Discovery** preference still gates it.

### Improved

- **A search result opens the title.** Each result row used to carry its own verb — *Download* for something already out, *More info* for something that wasn't — so two rows in the same list behaved differently, and only one of them let you reach the title. Clicking any result now opens the title, and everything you can do with it lives there: Download, the tracking control, and Recommend. Downloading from a search costs one more click than it did; in exchange every result works the same way.
- **A search result says what you already know about it.** In place of the bookmark, a row states **In library**, **On your list**, or **Tracking: Follow / Ask / Grab**. To put a title on your list from a search, open it and set **Tracking** to **List**.
- **A title you have saved says so on the Recommendations tab.** A friend's recommendation for something already on your list used to look identical to one you had never seen. It now reads **On your list**. Your watchlist itself stays quiet about it — every row there is on your list.

## v1.17.0 — 2026-09-08

### New

- **A download menu entry that also starts tracking.** *Download all* covers episodes that have already aired — the future was never part of it, though the entry implied otherwise by quietly starting to track the series. The menu now reads *Download season 1* / *Download all* / *Download all and track*, and only the last one follows new releases.
- **Every kind of friend activity flies on a title.** The marker on a title used to appear only for a friend's recommendation. It now carries a friend's love, like, watch and tracking too, on every surface it already appeared on, and a friend's note leads the title's page attributed to them by name.

### Improved

- **Your list and the tracking control are one thing.** A title used to have both an *Add to watchlist* button and a separate five-mode strip, which could contradict each other — taking a title off your list at *Grab* was a legal click that tore its tracking down as a side effect. There is now one control with six settings: **Off · List · Follow · Ask · Grab · Default**. *List* keeps the title on your list and nothing more; *Follow* and above keep its release calendar.
- **Off deletes.** Setting a title to *Off* removes it from your list along with its release calendar. It is not remembered as "off" any more, because nothing except you can turn tracking back on. The control says this before you click it.
- **Media Centaur no longer starts tracking a title on its own.** Adding a series to your library used to start following its releases at your global auto-grab setting, with nothing clicked. Nothing gets tracked now unless you say so.
- **Deleting a series from your library no longer stops tracking it.** Your setting for a title is yours; losing the files says nothing about whether you still want new episodes. Set it to *Off* when you are done with it.
- **A title's page reads top-down.** It used to open on bookkeeping — when you started tracking, a Delete link — with the tracking control sitting in the middle of loose text and moving down the page once you chose a setting. It is now the title, its metadata, the overview, the tracking control, and beneath that the release timeline and any activity. The control stays put.
- **The two-click confirm reads as a warning.** *Click again to …* inherited the dim styling of the control it replaced, so on icon-only rows it looked disabled, and a long label could overflow the button. It now has its own look: warning glyph, error tone, one line.

### Fixed

- **"Also grab future episodes" now grabs.** The checkbox in the download picker left the show on a setting that watches the calendar and downloads nothing, so future episodes never arrived. It sets *Grab*, which is what it says.
- **"Track these" on a plan's missing units says what will actually happen to them.** It used to promise Media Centaur would keep looking, on a setting that does not search. It now tracks the title and tells you what its own setting will do with those units — shown under Coming up, parked for approval, or fetched.
- **Adjusting a title's quality floor no longer starts tracking it.** Accepting lower quality on a plan board had to create a tracked title to store the setting on. The setting has its own home now.
- **Coming up dates a past release as what it is.** An episode that dropped in 1998 and is still missing was listed as *Tonight · Will grab*. A past release now reads its actual age — *Yesterday*, *5 days ago*, *May 1998* — and says *Searching*, which is what the ledger is doing. It stays listed for as long as you track the title; a release that landed drops off after a week.
- **The release timeline no longer says "Nothing scheduled" above a scheduled release.** Its featured slot skipped any past-dated release, so a drop from a few days ago that was still missing produced a contradiction with the row directly beneath it. The slot now features the first release that has not landed.
- **A title you own opens with its tracking control.** Opening an owned title from Coming up or your watchlist gave you a page with no way to stop the searching the row was reporting — the control was three hops away on the library page. It is on both.

### Upgrade note

This release migrates your database. Your watchlist and your tracking settings become one record per title, and your existing settings carry over: *Watch* becomes *Follow*, *Ask* and *Grab* stay as they are, and a title that was on your list without a tracking setting becomes *List*.

**Anything Media Centaur started tracking by itself stops.** That is every title you never put on your list — the ones picked up from your library, from *Download all*, or as a side effect of accepting lower quality on a plan. If a show you want was in that group, open it and set a tracking level again.

## v1.16.0 — 2026-09-07

### New

- **Your watchlist is now where you decide what happens to a title.** Open anything on it and a **Tracking** control sets one of five modes: *Off* (just remembered), *Watch* (new releases show up under Coming up), *Ask* (a release drops and a plan waits for your approval), *Grab* (a release drops and it downloads), or *Default* (follows your global auto-grab setting). Choosing a mode is what starts tracking a title, and it adds the title to your watchlist if it wasn't there — your list and the titles Media Centaur watches for are one thing now, not two.
- **Turning tracking off is remembered.** Set a title to *Off* and it stays off — through deleting it from your library, acquiring it again later, or taking it off your watchlist and putting it back. Nothing but you turns it back on.
- **Arming a title never starts a download by surprise.** A watchlist title you arm begins at *Watch*, whatever your global auto-grab setting says. Only a series Media Centaur picks up on its own, because you own it, follows the global default.

### Improved

- **A title keeps one page for its whole life.** Watchlisted, being downloaded, or sitting in your library — it used to change appearance and vocabulary at each step, across three different views. Now there are two: titles you have files for open in the library, everything else opens the same title view, and both carry the same release timeline and the same tracking control.
- **An owned series finally shows what's coming.** Its library page now carries the release timeline and the tracking control alongside its episodes, instead of a bell that could only say on or off. The bell is gone; the control that replaced it shows all five modes and what each one will do.
- **Coming up is the schedule and nothing else.** The collapsed "Not scheduled yet" line at the bottom is gone. Tracked titles with no announced date now live where you'd look for them anyway — on your watchlist, or in your library — each showing its tracking mode on the row.
- **Watchlist rows tell you more at a glance.** Each row now reads its tracking mode and its next release date after the type and year, so you can see the state of the whole list without opening anything.

### Fixed

- **A series you delete from your library no longer keeps downloading.** Media Centaur used to go on tracking and grabbing new episodes of a deleted series indefinitely, whether or not you had ever asked it to. Now deleting a series stops it — unless you had armed that series yourself, in which case it stays on your watchlist and keeps going at the mode you set. Take it off the watchlist to stop it.

### Upgrade note

This release migrates your database. Tracked titles keep their settings: a title you had set to ignore new releases becomes *Off*, one with auto-grab off becomes *Watch*, *Ask* stays *Ask*, and auto-grab-everything becomes *Grab*. Titles you had tracked by hand are added to your watchlist so they stay where you can find them.

One behaviour changes on upgrade, per the fix above: if you have a series that was deleted from your library but was still being tracked, and you never armed it yourself, it stops being tracked.

## v1.15.1 — 2026-09-07

### Improved

- **Empty pages now tell you what lands there and give you the one action that fills them.** A page with nothing on it used to be whatever its author had written at the time — a centred panel on Home, a bare sentence on Library, a small grey band on Discovery and the Apps launcher, a tick on Review — and several of them did no more than observe that the place was empty, which the empty screen already showed. Every empty page now works the same way and answers the same two questions: what appears here, and what to do about it. The Discovery tabs and the Apps launcher, which previously offered no action at all, now take you where the action is.
- **Watch History no longer shows an empty scoreboard.** Before your first finished watch the page stacked three zeroes, a blank year-long grid and a row of filters for nothing on top of the message explaining what the page is for. Those arrive once there is something to count. Filtering everything out is different — the filters stay, because they are what you adjust to get rows back, and there is a single *Clear filters* to undo it.
- **The guide is offered where you are most likely to want it.** It was reachable from one place, Settings → System. It is now also on the last page of the setup tour and on Home before your library has anything in it.

### Fixed

- **The setup tour no longer strands you at the media-directories step.** A media folder and a working TMDB key were both required before the tour would go forward, and neither step offered a way past: *Next* stayed dim and the page carried no other links at all. Installing before your drives were mounted, or before you had a TMDB account, left nowhere to go. **Skip the tour** now sits in the header of every step and takes you to the summary, which lists what is still unconfigured with an *Edit* link for each and lets you finish regardless. Nothing is lost — everything the tour sets can be set later in Settings.
- **The Status page no longer reports a fresh install as healthy.** All ten subsystem tiles showed a green dot and *No issues* on a machine where nothing had been set up, because the board counted only things that had gone wrong, and nothing had gone wrong for the plain reason that nothing had run. Opening Metadata showed *TMDB — not configured* in red next to the word *Healthy*. A subsystem that cannot start because something is missing now reads grey and *Not configured*, and opening it names the one setting that starts it. Green means set up and working.
- **Searching for a title without a TMDB key says so.** Typing a film into the Incoming search on a machine with no TMDB key answered *Nothing found on TMDB* — which reads as "no such title", when in truth the search never ran. The page now names what is missing and links to the setting, and says it before you type rather than after.
- **Home stops telling you to add a media folder you have already added.** Home's empty page always explained that nothing was there "because no media directory has been scanned" and pointed you at Settings, whether or not you had set one — which is exactly the state you are in the moment the setup tour finishes. It now tells the three cases apart: no folder yet, an import still running with a count of what is left, or folders set and nothing found, where it offers the scan on the spot.
- **The TMDB setup step says which keys it takes.** The field was labelled *API key (v4 read-access token)*, though the shorter v3 key has always worked too.

## v1.15.0 — 2026-09-07

### Improved

- **Artwork on a page now always means "this is what the page is about".** Home's backdrop is the picture of the title it is offering you, behind that title's name, synopsis and Play button. Library and Incoming had no such title — they showed a faded band of some *other* film's artwork, picked at random and rotated through the day, purely as decoration. Both bands are gone, along with the two *Library backdrop* and *Incoming backdrop* switches in Settings → Preferences that existed only to turn them off. Browse and Incoming keep the soft dark wash that gives every page its depth, so posters and rows now sit on flat dark and read at full contrast. Home's hero is untouched, and it still paints the instant the page does.

### Fixed

- **Posters are sharp again.** Every upright picture in Media Centaur — posters, the poster rails, the small artwork strips — was being served at two thirds of the size it was drawn at, then stretched back up by the browser. That is why posters looked soft and blocky, most visibly in the *Recently watched* strip on Discovery → Friends. Media Centaur asked its image resizer for a width and the resizer read it as the longest side, which is the same number for a wide backdrop and the wrong one for anything taller than it is wide. Upright artwork now arrives at the size it is actually drawn at.

### Upgrade note

Resized copies of your artwork are rebuilt at the correct size the first time each picture is shown, so posters sharpen up as you browse — there is nothing for you to do. The two backdrop switches are removed from Settings during the upgrade.

## v1.14.0 — 2026-09-07

### Improved

- **The Home backdrop is there the moment the page is.** Coming back to Home after visiting other pages used to show the page first and the big backdrop a beat later, filling in from the top. The picture was already downloaded; the browser was re-decoding the full 4K image on every return and painting the page without it in the meantime. Media Centaur now keeps the decoded picture ready between pages and draws it in the same frame the page appears, at full resolution. The Library and Incoming header backdrops work the same way.

## v1.13.0 — 2026-09-06

### Improved

- **Releases are matched by the id the indexer states, not by reading their name.** Deciding whether a search result really is the title you asked for used to mean reading its name and allowing a year either side, since release groups tag a film with whichever year their source used. Indexers already say which film or show each release belongs to, and that now decides it: a release carrying the right id counts even when its name is mangled or prefixed with a tracker's address, and one carrying another title's id is turned down however convincing its name looks. Names are still read for the releases that carry no id, which is most of what public torrent indexers return.
- **Foreign titles are searched under their original name as well.** A film listed under an English name is often published under its original one, or the reverse. Where the two genuinely differ a movie search now asks for both, and a release named either way is recognised as the film you wanted.
- **Cancelling a download is two clicks on the button itself.** Cancel arms and relabels to *Click again to cancel* instead of opening a dialog over the download; anything else you touch cancels it. Discard changed the same way in the last release.

### Fixed

- **Titles written with an accent find their releases again.** A title like *Noémie* went to the indexer exactly as it is written, and indexers treat *é* and *e* as different words — one search returned four results where the plain spelling returns thirty-eight. The few that did come back were then turned down anyway, because the accented letter did not match the plain one in the release name either. Both the search and the match now fold to plain letters first.

### Upgrade note

This release adds fields to plans, downloads, tracked titles and the search cache, and drops some that were no longer used. The upgrade runs by itself — there is nothing for you to do. Tracked titles fill in their new fields the next time they refresh, and searches cached before the upgrade are fetched again when they're next needed.

## v1.12.0 — 2026-09-06

### Improved

- **Movie searches take the best release available, not the first acceptable one.** A film often circulates under two different years — release groups tag it with whichever year their source used — so searching the title with its year finds only part of what exists. Media Centaur used to stop there as soon as it found anything meeting your quality preference, which meant copies published under the other year were never looked at. That is usually where the 4K releases are. Both searches now run and the best result across them wins, so a plan arrives already holding the best copy instead of asking you to open the swap picker and read through a list. The same applies to titles Media Centaur is tracking for you in the background, where nobody is there to go looking.
- **Searches only ask for the kind of thing you're looking for.** A movie search used to come back with anime episodes, ebooks, comics and music that happened to share a word with the title, and those filled the indexer's result limit before the real releases were reached. Searches now name the category they want, so a search that returned well over a hundred results returns only the few dozen that are actually the film — with nothing genuine lost.
- **Approving a plan closes it and puts you back on Activity.** Approving used to replace the plan with a pursuit window, so finishing a task left another window open over you. The download is under way and proceeds on its own; the in-flight row is on Activity to click into whenever you want the detail.
- **Discarding a plan is two clicks on the button itself.** Discard now arms and relabels to *Click again to discard* instead of opening a dialog on top of the plan. Anything else you touch cancels it.
- **Same-quality releases are ranked by how often they've been grabbed.** Seeder counts don't exist on Usenet, so releases of equal resolution and source used to be picked in whatever order they arrived. Media Centaur now falls back to the indexer's grab count, which is the closest equivalent.

### Fixed

- **Confirmations no longer open behind the window they belong to.** Discarding a plan or cancelling a download opened its confirmation *underneath* the plan window, where you could neither see nor click it — and the window on top swallowed every click, so there was no way to finish or back out. Both are reachable again.

### Upgrade note

This release adds two fields to the search cache and the upgrade runs by itself — there's nothing for you to do. Cached searches from before the upgrade are re-fetched the next time they're needed.

## v1.11.0 — 2026-09-06

### New

- **Friends have their own cards.** Discovery's Friends tab is now one card per person, with **You** first. Each card leads with the person's latest act — *watched S02E05 of Sample Show · 2h ago* — then a **Recently watched** strip of posters (**all N** shows the rest in place), the releases they are **Tracking**, and what they **Recommended** with a thumbs up or a heart. Every poster and title opens the same view as everywhere else, with Download, Track release and Add to watchlist. The friend's key, when you added them, and **Remove friend** sit in the card's footer.
- **Your card shows what your friends see.** What you recommended and, once sharing is on, what you watched and tracked. Open one of your own titles to delete it, which withdraws it from every relay and your friends' cards. This replaces the Feed's **Yours** scope.
- **Like or Love.** Recommending a title now asks how much: pick **Like** or **Love** in the Recommend dialog. Wherever a recommended title appears — Recommendations rows, watchlist rows, search results on Incoming, and the title views — a pennant flies from the right edge with the friend's name and a thumbs up or a heart on rose, several friends stacked with Love above Like.

### Improved

- **The Feed is Recommendations again.** The first Discovery tab lists only what your friends recommend, one row per title, the most recently recommended first. When two friends recommend the same title it is one row that names both, carries each friend's note, and moves to the top. Their watched and tracked titles are no longer rows in a timeline; they live on the friend's card, so a friend who shares what they watch can never bury a recommendation. The Incoming / Yours switch is gone.

## v1.10.0 — 2026-09-05

### New

- **Share what you watch and what you track.** Two switches under **Settings › Social › Sharing**, both off until you turn them on. **Share what you watch** tells your friends when you finish a movie or an episode; on a series they see the latest episode you finished, not every one. **Share what you track** tells them when you start tracking a release. Recommending always shares, as before. Each switch shares from the moment it is on, not what came before; turning one off stops new messages and leaves what was already sent until you delete it from the Feed.
- **The Feed shows who did what.** Discovery's Recommendations tab is now **Feed**, and every row leads with the act — *Sam recommended*, *Sam watched S02E05*, *Sam started tracking* — and how long ago. The title view says the same, and on your own rows the Delete option names what it withdraws.

### Improved

- **Friends' watched and tracked titles open like any other.** A row from the Feed opens the same title view with Download, Track release, and Add to watchlist, so a friend finishing a show is one click from your own copy.

### Relay note

- Watched and tracking messages need [social-relay](https://github.com/media-centaur/social-relay) **v0.4.0 or later**. Until a relay is upgraded it refuses them (the relay row under Settings › Social shows the reason) and Media Centaur sends them again on its own once it is.

### Migration safety

- Renames the recommendations table to *activities* and adds a *kind* column, so existing recommendations are kept as they are; the watchlist's provenance column is renamed to match. The update runs it automatically, nothing to do by hand.

## v1.9.0 — 2026-09-05

### New

- **Download a recommendation in one click.** On Discovery, every recommendation and watchlist row now opens a detail view: backdrop, logo, synopsis, director, rating, genres and top cast, plus who recommended it and their note. Press **Download** and the view closes while Media Centaur searches for a release; when it finds everything at your quality preference, the download starts by itself. **Track release** and **Add to watchlist** sit beside it, with Remove and Delete as quiet options where they apply.
- **Series download season 1 by default.** The chevron next to Download offers **Download all**, which fetches every aired episode you don't have and follows the show so new episodes arrive on their own.
- **The sidebar tells you when something is waiting on you.** A red count on **Incoming** shows how many download plans need a decision, and it stays until you approve or discard them. Review and Status use the same pill, so anything waiting on you reads the same way across the app.

### Improved

- **Rows show what is happening to a title.** Discovery rows say Planning, Downloading, Needs review, or In library, and update on their own as a search runs and when the file lands.
- **Plans that need a decision park on Downloads.** A one-click download that finds a gap, only lower-quality releases, or a title already being downloaded becomes a draft there, with the same board to steer and approve. Release tracking's automatic plans keep their behaviour.
- **The sidebar's Status dot moved** to the bottom corner of its icon so it never overlaps a count.

### Migration safety

- Adds one column to download plans (`approval_policy`, default *review*). Existing plans are unaffected; the update runs it automatically.

## v1.8.3 — 2026-09-05

### Fixed

- **A misnumbered episode file no longer floods a season with placeholder rows.** When a file's episode number was far above the season's real episode count (a filename read as episode 1080, or numbered by absolute episode), the title's season list filled every number in between with a faint "Episode N" placeholder, thousands of them, and the page slowed to a crawl. Placeholders now stop at the episode count TMDB reports; a file or scheduled release numbered above it gets its own row at the end.

## v1.8.2 — 2026-09-05

### New

- **Destructive actions ask twice, in place.** Dismiss all on Reconcile, Dismiss on Review, Reset all in Settings › Controls, removing a Watch History row, Stop tracking in a title's dialog, and Cancel pursuit now arm on the first click and fire on the second; any other click stands them down. Watch History no longer deletes a row first and explains afterwards.
- **Empty pages say what fills them.** An empty Home offers Add a media directory; an empty Watch History offers Browse the library. Both work with the d-pad.

### Improved

- **Every dialog works with a controller.** The clear-database, recommend, manage-apps and history dialogs used to trap the d-pad. Every dialog is now the active overlay while it is open, its controls are reachable, and Back closes it. Review's search and candidate buttons are reachable too.
- **The cursor is unmistakable.** In keyboard or controller mode only the focused poster draws an outline. The mouse hover ring on posters is gone; the play overlay is the hover cue.
- **Dimmed text stays readable.** Secondary text across the app keeps a minimum contrast; only icons, separators, placeholders and disabled controls go fainter.
- **Long paths truncate from the start** so the part that differs stays visible, with the full path in the tooltip — media directories, excluded paths, drives, and the setup tour.
- **Tiles signal trouble with a tinted wash** instead of a coloured edge bar, on the acquisition tile and the health tiles.
- **Typing in a dialog survives a stray click.** The manage-apps and media-directory dialogs stay open until you close them.
- **Lists keep their place across updates.** Review groups, search results, episode rows, extras and cast cards no longer jump when data changes underneath them.
- **Browser tabs carry the page name** on every page, and the System section keeps one primary button, Update now. The Manage toggle keeps its label with a pressed state instead of flipping to Back.
- **Faster and quieter.** A changed series rebuilds its detail rows in one pass instead of once per episode; the app holds the database write lock far less when idle; opening Settings no longer walks every image on disk; idle memory is lower.
- **Failures say what failed.** A rejected TMDB key is logged naming Settings › TMDB; a crashed search or connection test clears its spinner and tells you; a title's Manage panel shows "Reading files…" or a failure line instead of "0 files, 0 B" while it works.

### Fixed

- **A failing release-tracking sweep could take the whole app down.** When a sweep hit an error, the tracker crashed, restarted, and crashed again until the app gave up and shut itself down. A failed sweep is now logged and the next sweep simply retries.

### Migration safety

- No database migration runs on update.

## v1.8.1 — 2026-09-05

### Fixed

- **An acquisition plan could show a search result that belonged to a different title.** Switching from one plan to another could leave the previous plan's "Searched: … — N found" status line showing under the new plan's card, sometimes permanently if that plan wasn't actively searching. Opening a plan now always starts its status line fresh.

### Migration safety

- No database migration runs on update.

## v1.8.0 — 2026-09-04

### New

- **A Connections tile on the Status page.** Every server Media Centaur talks to — TMDB, the TMDB image CDN, Prowlarr, your download client, GitHub — gets a row: requests that went out and errors in the last 15 minutes with session totals, median response time, and how many requests the response cache answered instead. The TMDB row shows how many of its rate-limit slots are in use; that figure moves here from the Metadata tile. Expand **Recent requests** for the last 20 calls with their status and timing. The tile turns amber when most recent requests to TMDB or its image CDN are failing.
- **TMDB answers are cached.** Search results and title details are kept for as long as TMDB says they stay fresh, about an hour for searches and eight hours for details, and repeated lookups are answered locally. Searching the same title again in Incoming or Review is instant, and importing a season fetches the show once instead of once per episode. Release tracking and the Settings **Test connection** button always ask TMDB directly.

### Improved

- **The Status and Library pages update the moment import activity changes** instead of polling once a second, and stay quiet when nothing is happening.
- **The Settings System card and the Console are complete on first paint** rather than filling in after the page loads.
- **A retired `watch_dirs` key in `media-centaur.toml` stops startup with a message naming its replacement** instead of being silently ignored.
- **Old addresses no longer redirect.** `/download`, `/upcoming`, and `?section=` links from before the page split return not found; update any bookmarks to the current pages.

### Fixed

- **Approving a movie in a plan lost its download identity.** The approve step looked its search up under the wrong key, so every movie grab went out without an infohash and was recorded at unknown quality. Approved movies now pair with their download and record the quality that was chosen.
- **A failed artwork download reported success with nothing saved.** It is now reported and logged as the failure it is, so a missing poster can be retried.

### Migration safety

- No database migration runs on update.

## v1.7.3 — 2026-09-04

### Improved

- **Runtime and framework updates.** Media Centaur now ships on the current Erlang/OTP and Elixir runtimes and the latest releases of its web framework, job runner, and HTTP stack. These carry upstream security and stability fixes. Nothing changes in how the app looks or behaves, and no database migration runs on update.

## v1.7.2 — 2026-09-04

### New

- **Every relay has its own row on the Status page.** Open the Social tile's drill-in to see each relay's state, when it entered that state, the last thing it complained about, when it was last heard from, and when the next reconnect attempt is due.
- **Status tiles react to live conditions.** When a subsystem raises a condition, such as a relay that stays unreachable, a download client that cannot be reached, or a failed update, its tile colours the moment the condition is detected and clears on its own when the condition ends. Before, only logged errors reached the board.

### Improved

- **Deleting a recommendation now works end to end.** With the private relay at v0.3.0 or later, Delete under Recommendations → Yours removes the entry from the relay and from your friends' lists, and a friend's deletion reaches you even if you were offline. A relay that does not understand deletions is reported on the Status page as rejecting a deletion. The Incoming view lists a withdrawn recommendation as withdrawn.
- **Recommending the same title again right after deleting it sticks.** A recommendation sent within the same second as its deletion was discarded by the relay and re-sent on every connect. The new one is now stamped strictly after the deletion.
- **Reconnecting reads the whole feed again.** v1.7.0 remembered how far it had read from each relay and asked only for newer messages. That skipped a withdrawal published late with an older timestamp, such as one made while its sender was offline. A relay holds one record per person per title, so re-reading is cheap and misses nothing.
- **Unresponsive relays are noticed.** The app now pings each relay and treats one that does not answer within ten seconds as down, instead of waiting for the connection to fail on its own.

### Fixed

- **A relay drop showed up twice on the Status page.** Losing a relay opened an issue under Social and a second one under System for the same event. The transport line stays in the console; only the Social condition reaches the board.
- **Issues opened during a session had no title.** An issue that appeared while the app was running showed a blank headline until the next restart.
- **Web framework security patches.** Phoenix and its HTTP stack are updated for two published advisories.

### Migration safety

- The relays table loses its read-cursor column, which the whole-feed sync no longer needs. Nothing to do.

## v1.7.1 — 2026-09-03

### Fixed

- **Switching subtitles mid-episode works again.** On a series or movie where you had once turned subtitles off, picking a subtitle track from the player's track menu selected it but never showed it; the words only appeared after you closed the player and reopened the episode. The player launched with subtitles hidden for the whole session in that case. It now launches with no track selected instead, so a track you pick shows immediately.
- **The Recommend window shows the poster.** Recommending a title from your library opened the window without its artwork. The poster now comes from the library's own image store.

## v1.7.0 — 2026-09-02

### New

- **Withdraw a recommendation.** The Discovery page's Feed tab is now **Recommendations**, with two views: **Incoming**, what your friends recommended, and **Yours**, what you sent. Every row under Yours has **Delete**, which takes the recommendation off the relays and out of your friends' lists. A friend deleting theirs removes it from your list too, even if you were offline at the time. Deleting needs a relay that understands deletions; the private relay gains that in its next release, and until then a deleted recommendation disappears for you and is withdrawn from the relay as soon as it can be.
- **Your identity and relays live under Settings → Social.** The key friends add you by, the secret-key backup and import, and the relay list with each relay's live state are on their own Settings section, always shown. The Discovery page's third tab is now **Friends** and holds only the people you follow.
- **The wire protocol is documented.** The wiki page *Social Protocol* is the full contract for every message Media Centaur puts on a relay, for anyone running a relay or writing another client.

### Improved

- **Reconnecting fetches only what is new.** The app remembers how far it has read from each relay and asks for newer messages only, in pages, instead of re-reading everything on every connect.
- **Recommend from a title's page.** The paper-plane control on a movie or series page is the one place to recommend from; the watchlist row's Recommend link is gone.

### Fixed

- **Relays reconnect after a restart.** In v1.6.0, relays connected only when you added one or changed your identity; after a restart, nothing connected until you did. They now connect at start-up.

### Migration safety

- The watchlist's old flat title columns, superseded in v1.6.0, are dropped. Any entry still missing its combined title is converted first, so nothing is lost.
- Recommendations gain two columns for withdrawn entries, and relays gain a read cursor. Both are added empty; nothing to do.

## v1.6.0 — 2026-09-02

### New

- **Recommend titles to your friends, and read what they recommend to you.** The new Discovery page has three tabs: **Feed**, **Watchlist** and **Social**. On Social you hold your own identity (a key the app generates for you, with export and import), the relays you connect to, and the friends whose recommendations you read. Recommendations travel over Nostr relays you choose — no account, and no server we run. Send one from any movie or series page, or from a watchlist row, with an optional note; anything a friend sends shows up in your Feed, where you can add it to your watchlist. Early preview, behind the **Discovery** preference in Settings.
- **Run a private relay for your friend group.** The companion project [social-relay](https://github.com/media-centaur/social-relay) is one small container with a list of members' keys; only those keys can read or write. The wiki pages *Social* and *Hosting a private relay* walk through both sides.
- **A Social tile on the Status page** shows how many relays are connected, the last thing one complained about, and how many recommendations you have sent and received.

### Improved

- **The Watchlist is now a tab of Discovery** (`/discovery/watchlist`). Your saved titles carry over, and the **Discovery** preference replaces the old Watchlist one, keeping your setting.

### Fixed

- **The Incoming page's *Tracked* marker could land on the wrong search result** when a movie and a series shared the same TMDB number. Results are now matched on both the number and the type.

### Migration safety

- Watchlist entries now store their title as one value; existing entries are converted automatically, and the old columns are dropped in the next release.
- New `relays`, `friends` and `recommendations` tables are created empty. The `show_watchlist` preference row is renamed to `show_discovery`.
- The new dependencies are pure Elixir: nothing extra to install, and no change to the install footprint.

## v1.5.0 — 2026-09-01

### New

- **The plan board's episode grid works with a keyboard or gamepad.** Arrow into the grid and every episode cell takes the cursor; the line under the grid names the episode under the cursor (or the pointer) and its best release — so the per-episode facts that used to live only in mouse tooltips are readable from the couch. Up and Down move between the board's verdict, the grid, and the releases and footer; Escape or B still closes the board from anywhere.

### Improved

- **A title's lower-quality acceptance is visible where the title is managed.** When you have pressed *Take lower quality for this show* on a plan board, the title's own view (open it from Coming up) now shows the acceptance under *Automation* with a **Reset** button. Until now the only way back was Undo on the board itself, which is gone once the plan is approved or discarded.

## v1.4.0 — 2026-09-01

### New

- **The plan board now tells you what the world actually offers.** When a search finishes, the board leads with a plain-language verdict — for example, *"1 episode was found at your quality preference — the other 21 are available only in lower quality."* — instead of reporting those episodes as unfindable. Episodes that exist only below your quality preference show as blue-outlined cells in the season grid rather than amber gaps, and the step-by-step search narrative folds into a collapsed **How we searched** line for when you want the receipts. This applies to TV shows as well as movies; previously only movies counted lower-quality releases.
- **Take lower quality for this show.** Older shows often exist on indexers only as SD or 720p rips. One press on the board grabs the best release that exists for each affected episode and remembers the acceptance for that title, so later seasons and re-searches don't ask again. Your quality preference for everything else is unchanged, the board shows an accepted line with **Undo**, and the pursuit header reads *lower quality accepted* rather than an internal setting name. Accepting on a show you weren't tracking starts tracking it — that's where the per-title acceptance lives.
- **Stop a running search with one press.** While a plan is still searching, the footer offers **Stop searching** — no confirmation, since nothing has been grabbed — and it takes effect within one search rather than at the end of the ladder. Discard-with-confirmation remains for finished plans.

### Improved

- **Downloads that have finished leave the in-flight lists.** Both the pursuit page's file list and the In Flight card drop files at 100%, and a multi-file download's header now reads *"N of M finished"* instead of narrating one file's progress.
- **Download rows use their width.** On the Incoming page, each row's progress, ETA, size, and client now sit beside the cancel button instead of being glued to the filename with empty space after them; the pursuit page's file list also has more breathing room.

### Fixed

- **DVD rips now win over broadcast rips when nothing better exists.** The source ranking had no tier for DVD rips, so a choice between a DVD rip and an SDTV rip came down to the order the indexer returned them. DVD rips now rank with the disc encodes — above broadcast and unclassified rips, below WEB-DL and BluRay.
- **Modal windows keep a steady width.** The plan board could widen slightly as rows changed during a re-solve, because a long release name was allowed to stretch the panel. The panel width is now fixed by the window size; long names wrap or truncate inside it.
- **Tracking a title you already track no longer errors.** A duplicate track attempt is now reported as already tracked instead of failing.
- **The Status page no longer lists the same fault more than once** when it recurs with only a differing timestamp.

## v1.3.0 — 2026-08-29

### New

- **Clear the search with one click.** The search box on the Incoming page now shows an ✕ at its right edge whenever you've typed something — click it to empty the box and dismiss the results. It works in both search modes, and the box refocuses so you can type the next search straight away.

### Improved

- **The Steam game picker got roomier.** Add app → Steam now opens as a wide dialog with a three-column grid instead of a narrow two-column tower, and the list scrolls inside the dialog instead of growing past the screen — including at larger interface scales, where the old picker could overflow entirely.
- **Game names sit below the artwork.** Picker tiles no longer print the name over the banner art, where it fought the game's own logo — each tile is now clean art with the name underneath.

### Fixed

- **Newer Steam games no longer show a broken image in the picker.** Steam changed how it hosts game artwork, and recently released titles had no image at the address Media Centaur used. The picker now finds their artwork reliably.
- **Steam artwork stays current instead of quietly going stale.** Banner art now comes from the game's current store listing rather than an outdated copy, both in the picker and for the apps you've added. Launching an app also refreshes its stored artwork in the background, so cards keep up as publishers rotate their art.

## v1.2.0 — 2026-08-28

### New

- **Launch other programs from Media Centaur with the new Apps page.** Apps is a launcher for things outside your media library — Steam games, emulators, anything you can start with a command. Great for a shared living-room machine: whoever's holding the controller can start a game without leaving Media Centaur. Turn it on with the **Apps** toggle under Settings → Preferences (off by default) and it appears in the sidebar.
- **Add your installed Steam games in a couple of clicks.** On the Apps page, open **Manage → Add app**. The Steam tab lists the games installed on the machine, artwork included — click one to add it. Media Centaur reads Steam's own files to find them; no Steam login or API key involved. Launching a game starts it through the Steam client.
- **Or add any program by command.** The Manual tab takes a name and the command you'd type in a terminal — one line, quoting and environment variables work as expected. Apps without artwork get a clean monogram card.
- **Launching is hands-off by design.** Apps start detached: they keep running if Media Centaur restarts, and closing Media Centaur never closes them. Cards respond to keyboard and gamepad navigation like the rest of the interface.

This update adds a new database table, created automatically during the update.

## v1.1.0 — 2026-08-20

### New

- **Back is now the way to the main menu.** Press Escape (keyboard) or B (gamepad) from anywhere on a page to jump to the sidebar, landing on the current page's entry; press it again to return to where you were. Left no longer slides into the sidebar — it only moves within the page, so overshooting a row can't pull you out of it. Escape still closes an open title page first, then reaches the menu on the next press. The controller hint bar shows the new **B — Menu** shortcut.
- **Collapse the sidebar without a mouse.** The Collapse control at the bottom of the sidebar is now part of keyboard and gamepad navigation — walk down to it and press Enter / A to pin the rail, and again to expand it. Moving the highlight over it never toggles anything; only a deliberate press does.

### Improved

- **The Watchlist sidebar entry is now opt-in.** The watchlist is an early preview and its shape may still change, so its sidebar entry hides behind the new **Show watchlist** toggle under Settings → Preferences (off by default). Nothing is lost when it's off: saved items are kept, the bookmark buttons stay in place, and the page remains reachable at `/watchlist`.

### Fixed

- **Auto-played episodes start at the beginning.** When you resumed an episode partway through and let the next one auto-play, the next episode could start at the same offset instead of from the start.
- **Exiting the player now declines the next episode.** Quitting playback during the end-of-episode countdown no longer queues the next episode anyway — leaving the player is the "no".

## v1.0.0 — 2026-08-19

Media Centaur 1.0. The core experience — finding, downloading, organizing, reviewing, watching, and tracking your library — is complete and stable. Releases continue as 1.x from here.

### New

- **Save titles for later with the watchlist.** A bookmark button on media-search results and on a title's page saves it to the new **Watchlist** page in the sidebar. Remove takes a title off the list whenever you're done with it.
- **Watchlist entries offer the right action for where each title stands.** **Download** opens the planning flow, **Track release** follows a title that isn't out yet, and titles already in your library are marked **In library** and link straight to their page — when a download you planned finishes importing, the entry flips to In library on its own.
- **Search results mark what you already have.** Media-search rows now show an **In library** note next to titles your library already holds — no more opening the planning flow just to find out.

This update adds a new database table, created automatically during the update.

## v0.127.1 — 2026-08-18

### New

- **Episodes play on through.** When a TV episode ends, the next one now starts in the same player window — no trip back to the library between episodes. While the credits roll, a **Next Episode** button appears in the player to skip ahead early. Turn it off with the **Auto-play next episode** setting under Settings → Preferences (on by default); the change takes effect at the next episode boundary, no restart needed.
- **Movie pages link to Letterboxd.** A small Letterboxd button now sits beside the Manage cog on every matched movie's page, opening the film on letterboxd.com in a new tab — log it in your diary or read what others thought. It's a plain link: no Letterboxd account or API key involved. Turn it off with the **Letterboxd links** setting under Settings → Preferences (on by default).

## v0.127.0 — 2026-08-17

### New

- **Play straight from a card.** Rest your mouse on any title on the Home or Library page and a play button appears — one click starts playback at your resume point, without opening the title's page first. Clicking anywhere else on the card still opens the title as before. Collections open their page as usual — pick the film from there.
- **"Play button on cards" setting.** The hover play button can be turned off under Settings → Preferences if you prefer the title page as the only route to Play. It's on by default.

### Improved

- **Play buttons no longer detour through the title page.** The featured title's Play button now starts playback immediately; "More info" still opens the title page whenever you want the details.

### Fixed

- **Home page cards show a pointer cursor** when hovered with a mouse.

## v0.126.5 — 2026-08-17

### New

- **Pick between best-quality and space-saving downloads.** A new **Release size preference** under Settings → Acquisition decides which release wins when several are available at the same resolution: *Best fidelity* grabs untouched sources first (remuxes — expect large files), while *Save space* prefers compact encodes. Nothing is ever excluded by the choice — if the only release is a remux, it's still grabbed.

### Improved

- **Settings is organized around what you're doing.** Sections are named for the task, not the machinery: the Pipeline section is now **Media Import**, update options live on the System section's Updates card, recoverable repair actions have their own **Maintenance** section (Danger Zone keeps only the irreversible), and Release Tracking's refresh interval now lives under **Acquisition** with the rest of the download settings. Old bookmarks and links redirect to the new places.
- **Background services say what they do.** The Services toggles — and the matching tiles on the Status page — now read **File watching**, **Media import**, and **Artwork downloads** instead of Watchers, Pipeline, and Image Pipeline.
- **Scan now lives with your media directories.** The manual scan button appears once, on Settings → Library next to the directories it scans, instead of also being duplicated under Services.
- **Directory ignores explain themselves.** Settings → Media Import now has **Ignored folder names** and **Extras folder names** (folder names matched anywhere within your media, like `Sample` or `Extras`), while Library → Excluded directories takes specific paths — and each points to the other so it's clear which one you want.

### Fixed

- **Floating panels no longer show a dark edge over artwork.** Glass surfaces sitting on bright hero imagery had a visible dark rim along their border; they now blend cleanly.
- **Collapsed-sidebar tooltips match the sidebar's labels.** Hovering a collapsed sidebar icon shows its name in the same size and weight as the expanded sidebar, instead of a smaller, bolder face.

## v0.126.4 — 2026-08-15

### Improved

- **Mixing mouse and keyboard works naturally now.** Pressing Escape to close a window, Backspace to clear a search, or typing into a field no longer switches the app into keyboard-navigation mode. Focus highlights and the shortcut hint bar only appear when you actually start navigating with the arrow keys or Enter — and the page no longer scrolls on its own while you're driving with the mouse.

## v0.126.3 — 2026-08-15

### Improved

- **Notification toasts match the rest of the app.** The pop-up messages in the top-right corner — saves, errors, reconnect notices — now appear on the same dark glass panels the app uses everywhere else, instead of solid colored boxes. Error toasts carry a red tint across the whole panel; routine notices stay quiet with just a colored icon. The close button is gone: click anywhere on a toast to dismiss it, and routine ones still dismiss themselves.

### Fixed

- **Coming Up now says when a date is a theater premiere.** A movie tile used to read a bare "Tonight" even when the date was a theatrical release Media Centaur will not download. Theater dates are now labeled "In theaters", movie release dates read "Today" instead of "Tonight", and a movie's extra release dates no longer inflate the "+ N more this season" count.

## v0.126.2 — 2026-08-14

### Improved

- **Clicking the current page in the sidebar now scrolls back to the top.** If you're deep in a page and click its sidebar entry — Home on Home, Library on Library — the page glides back to the top instead of reloading in place.

## v0.126.1 — 2026-08-14

### Improved

- **The detail view's darkening starts higher.** On a movie or show's detail view, the dark backing behind the description and episode list now begins further up the artwork, so the text sitting over bright imagery is easier to read.

## v0.126.0 — 2026-08-14

### Improved

- **Home rows show the movies you're watching, not their collections.** Continue Watching, Recently Added, and the top banner now show each in-progress film from a collection as itself — its own artwork and its own progress line — instead of one combined collection card with a blended percentage. Collections still appear as a single entry on the library page and as the film strip inside their detail view.

### Fixed

- **Closing a detail view with Escape no longer jumps the page to the top.** Opening an entry with the mouse and closing it with the Escape key used to scroll the home page back to the banner. The page now stays where you were, with the entry you opened highlighted.
- **The watched toggle in a collection's film strip line reads "Watched" in both states.** It previously switched to "Mark watched" for films you hadn't seen, making the line jitter as the label changed width.

## v0.125.0 — 2026-08-13

### Improved

- **The film strip in a collection's details now scrolls like the home page rows.** When a collection holds more films than fit across the panel, the edge now fades out to show there is more to see, and browsing the strip with a controller or keyboard slides it smoothly under the selection instead of pinning the selection against the edge.

## v0.124.0 — 2026-08-13

### New

- **Movie collections open on the movie, not a list.** Opening a collection now shows one film at full size — the one you'd continue with — exactly as if you had opened that movie on its own: its artwork, synopsis, runtime, Play button, and its own Cast view. A strip of wide artwork tiles below covers the whole collection: a check marks films you've watched, a progress line marks the one you're partway through, and an announced-but-unreleased part appears as a muted tile with its release date. Picking a tile switches the page to that film — it never starts playback; Play does that.
- **Mark a film watched from the play line.** The film currently showing has a watched toggle on the far right of the Play button's line, so you can tick a collection entry off (or untick it) without playing it.

### Improved

- **A movie's progress now shows on the artwork.** A movie you're partway through carries the same glowing progress line along the bottom edge of the artwork a series does, and the facts line beneath shows the time left ("29m left") in place of the release status. The old progress bar that sat between the facts and the Play button is gone — the panel under the artwork is tidier for it.

## v0.123.2 — 2026-08-13

### Fixed

- **Detail views no longer end in a pale strip.** The backdrop artwork now fades out completely at the bottom edge of the view. Short views — a movie collection with a couple of entries, and most series — stopped the fade partway and left a grey band under the last row.

## v0.123.1 — 2026-08-11

### Improved

- **Movie detail views sit better on the page.** A movie's detail view is shorter than a series', and it used to sit noticeably low as a result. It now centers slightly above the middle, in line with the other detail views.
- **Home rows fade at the edges.** Rows that scroll sideways now fade out where they leave the screen instead of cutting off hard.

### Fixed

- **Settings keeps your place in the section list.** With keyboard or gamepad navigation, moving the cursor out of the Settings section list and back in now lands on the section you have open instead of jumping to the first one.

## v0.123.0 — 2026-08-11

### Improved

- **You can now tell a download's transfers apart.** When a download runs several transfers at once, each queued or moving strip on the Incoming page shows the release name and its total size instead of an identical, anonymous bar.
- **Swapping a release is one click.** The alternatives panel now lists releases as a single-select list with the currently assigned release anchored at the top, so you can see what you'd be replacing before you pick. Choosing a release swaps it immediately, and the panel has its own close button.
- **The None quick action clears the season picker.** When choosing which seasons to grab, picking None deselects everything in one step.

### Fixed

- **One database hiccup no longer shows up as several identical issues.** A momentary write conflict that touched multiple database connections listed the same fault once per connection on the Status page; it now appears as a single issue.

## v0.122.0 — 2026-08-11

### New

- **When nothing can be found, the download plan now shows what the search actually established.** Instead of a generic "not available right now", the plan states what happened: releases came back but none matched the title, your indexers genuinely returned nothing, or the answer comes from an older cached search. The line beneath shows the exact queries that ran and how fresh the check is — so you can tell at a glance whether searching by hand would be worth your time. If the search couldn't reach any indexer, the plan still says availability couldn't be checked, as before.
- **See — and pick from — releases the title matcher turned down.** When a movie's searches find releases but none pass the title check, **Show them anyway** lists every rejected release with the reason (didn't match this title, flagged suspicious, or excluded by you earlier). If the matcher got one wrong, choosing it downloads that release — your recourse when you know a release really is the right title.

## v0.121.0 — 2026-08-11

### Improved

- **Download details now open like library titles.** Clicking a download on the Incoming page shows the same full-screen view the rest of the app uses — the title's backdrop with its logo pinned over it, and the download's progress, coverage, and history beneath. If the artwork isn't cached yet, it's fetched in the background and appears in place. This was the last surface still using the older header layout; every title view in the app now shares one look.

## v0.120.0 — 2026-08-11

### New

- **Search results and tracked titles now open like library titles.** Picking a title from search, and opening a tracked title from Coming up, now shows the same full-screen view your library uses — the title's backdrop with its logo pinned over it, details and actions beneath. Tracked titles also show their logo now, not just the name.
- **Artwork for tracked and downloading titles cleans up after itself.** Media Centaur keeps artwork for titles you track or download in a small local cache, and removes each entry automatically once nothing references the title anymore and it hasn't been used for a week. Untracking a show no longer deletes its artwork immediately — re-tracking within the week finds it instantly.

### Improved

- **The Status and Incoming pages got the calmer page backdrop** already used elsewhere in the app.
- **Clearer keyboard/gamepad cursor on tab rows.** Zone tabs now show a soft highlight for the focused tab instead of a ring that collided with the active-tab underline.

### Fixed

- **Cached artwork could collide between a movie and a TV show** that happen to share the same TMDB number — each now has its own cache entry. Existing artwork is moved to the new layout automatically at startup.
- **Error-report state now loads in the right order at startup**, so error buckets are ready before the caches that read them.

This release includes a database migration and a one-time artwork folder reorganization; both run automatically when the app starts after updating.

## v0.119.4 — 2026-08-10

### New

- **Sort the library by what you watched last.** The library's sort menu gains **Recently Watched**, which puts the titles you played most recently first. The Home page links into it: Continue Watching's **See all** now opens the library in that order, and Recently Added's opens the library's default Recently Added view. The separate "in progress" filter is retired — the sort surfaces the same titles, in a more useful order.
- **The Status icon warns you about live problems.** When a tile on the Status page turns red, the Status icon in the sidebar carries a small red dot. It marks a current condition, not something to acknowledge — visiting the page doesn't clear it; the dot goes away when the problem does.

### Fixed

- **Pages open at their own scroll position again.** Scrolling down one page and then moving to another with a keyboard or gamepad could land the new page scrolled to wherever the old one had been — for example, scrolling down Home and entering the Library could open the Library part-way down. New pages now open at the top, and going back still returns you to where you were.
- **Status drill-in panels fit narrow windows.** The card grids inside a Status drill-in sized themselves to the whole window rather than the panel they sit in, so at half-width the labels and counts overflowed. They now track the panel's actual width, including under UI scaling.
- **Sidebar icons keep their size.** Expanding the sidebar no longer shrinks the icons in the System group.
- **The cursor ring stays inside the library's type filter.** Moving the keyboard cursor onto the Movies/Series filter no longer draws its highlight outside the pill.
- **The Watcher tile now reads "File Watcher."** A clearer name for the service that watches your media folders.

## v0.119.3 — 2026-08-09

### Fixed

- **The pinned title block in a detail view is opaque again.** When you scroll a long episode list, the title and play controls pin to the top of the panel. Since v0.118.0 the backdrop behind that pinned block was missing — the release build silently dropped the style rule that paints it, so the list showed through the title. The rule now survives the build, and every future release is checked for it before it ships.

## v0.119.2 — 2026-08-09

### Fixed

- **Delete buttons now show progress while files are being removed.** After you confirm a delete in an entry's Manage view, the button now reads "Deleting…" and all delete actions stay disabled until the deletion finishes. Previously the button snapped back to normal, leaving no sign that anything was happening.

## v0.119.1 — 2026-08-09

### Fixed

- **The Home page no longer jitters after arriving from a scrolled page.** Leaving a page while it was still gliding toward the cursor — for example scrolling to the bottom of the Library and heading straight to Home — could leave that motion running against the new page, making it shake or stick to the bottom. Scroll motion now always stops when you leave a page.

## v0.119.0 — 2026-08-08

Movies get the same title-page treatment as series, collections orient around what's next, and every progress bar now measures the same thing.

### New

- **A movie opens on its overview.** A movie's title page now opens on the essentials — artwork, Play, and the synopsis — and the cast is a view you visit, the same shape as a series: the button beside Play reads **Cast**, and the way back always reads **Overview**.
- **Collections orient around what's next.** A movie collection's title page now works like a series page: it opens at the film you'd continue with, carries the thin progress line under its artwork, and lists its films as compact rows — each film's poster and synopsis open on demand.

### Improved

- **Every progress bar measures the same thing.** The title page's progress line, the bars on library posters, and Continue Watching all now show how much of what's actually in your library you've watched. Films and episodes you don't have no longer count against a title's progress, and a series' line spans the whole series rather than just the current season.
- **A denser library wall.** Library posters are slightly smaller and tighter, so more titles fit on each row — and every poster in the app now shares that one size, so the library grid and the home page rows agree.
- **The page glides instead of jumping.** Climbing with a keyboard or gamepad from the episode list, cast grid, or Manage view back to the Play row glides the title page back to its top, and entering the library's toolbar carries the page smoothly to the top instead of snapping there.
- **The background service picks itself back up.** If something outside the app stops the Media Centaur service, it now restarts on its own instead of staying down.

### Fixed

- **A movie's title page no longer grows a needless scrollbar.** A movie whose page fits entirely on screen still showed a scrollbar with nothing to scroll to; the page now sits still, and the synopsis keeps proper clearance from the bottom edge.

## v0.118.0 — 2026-08-08

The Manage view has been rebuilt around cleaning up, and keyboard and gamepad movement across the title page's views is steadier.

### New

- **Manage is built for cleaning up.** Everything you'd do to a title now sits in one card at the top — **Delete all files** with the space it frees, **Rematch**, **Refresh artwork**, and the title's IDs — and your files appear as one row per folder, each with its count, size, and its own **Delete**, instead of a wall of every file. Open a folder to see its files, in order, with their quality badges and technical details. Titles with only a few files open with them already showing. Deleting still confirms in place with a second click — no pop-up.

### Improved

- **The Manage view navigates spatially.** With a keyboard or gamepad, Down drops from the buttons through the tool card into the folder list; the tools sit to the side, reached with Left/Right. Up climbs back the same way — and that now works everywhere on the title page, including from the top of the episode list to the Play row, where Up used to stop dead.
- **The lead cast names its episode.** The group at the top of the Cast view sits under a heading naming the episode it belongs to, and the cast filter moved up beside the title block so it stays at hand however far you scroll the grid.
- **Leaving a page closes what was open on it.** Moving to another section — Home, Library, Incoming — closes any open title page or dialog there, so coming back shows the page itself. Your tab, sort, and filters are still remembered.
- **Reset to default sits with the tracks it resets.** The Remembered tracks note in Manage keeps its reset button right beside the languages it clears.

### Fixed

- **Coming back to the episode list finds your episode again.** After visiting the Manage view, pressing Down from the button row could land on the first season header instead of the episode you're watching. Each view now keeps its own memory, so Episodes always returns to your place.
- **Buttons no longer stay lit after the app moves focus.** A button the keyboard cursor had rested on could keep its pressed look while you were using the mouse; it now returns to normal until you actually point at it.

## v0.117.0 — 2026-08-08

The title page's second view has been rethought around the people on screen, and moving around the title page with a keyboard or gamepad is steadier.

### New

- **More info is now Cast.** The title page's second view drops the facts grid and puts the cast first: photos, character names, and how many episodes each person appears in. For a series it leads with the cast of the episode you'd get by pressing Play — everyone else follows under **Other episodes** — with both groups ordered by who appears most. Long casts page in with **Show more**, and the filter still searches everyone, down to a one-scene guest. Existing libraries: press **Refresh series credits** in Settings → Library Maintenance once to fill in episode counts and per-episode casts for shows imported before this release.
- **Your files' technical details sit on the files themselves.** The Manage view's file list now shows what each file claims about itself — its embedded title, measured length, resolution, video codec, and audio format — right under the file name, next to the quality read from the name. A renamed or mislabelled release stands out at a glance. Detected subtitle languages and the **Remembered tracks** setting moved to Manage too, alongside the files they describe.

### Improved

- **One view button, named for where it goes.** The title page had grown a second row of controls; it now carries a single button beside Play that always names its destination — **Episodes**, **Cast**, **Movies** — plus the Manage cog. It never says "Back", so you always know where pressing it lands.
- **The title page navigates as two parts.** With a keyboard or gamepad, the button row and the list below it are distinct regions: Down enters the list, Back climbs out, and Left/Right work within each part instead of jumping between them.
- **The mouse wheel wins.** Scrolling a page with the wheel no longer fights the keyboard or gamepad cursor for control of the page position — whatever you scrolled to stays put until you navigate again.

### Fixed

- **Each view keeps your place.** Switching between Episodes, Cast, and Manage no longer loses your scroll position — each view remembers where you were, and coming back lands you there.
- **No more jitter around the pinned title block.** Moving the cursor near the title area that stays pinned while the episode list scrolls could nudge the page for no reason, or leave it slightly misplaced after an update from the server.
- **Down from a row goes straight down.** Moving down out of a home-page row could land the cursor a few cards sideways from where you were; it now drops to the card directly below.

This release includes a database migration; it runs automatically the first time the app starts after updating.

## v0.116.0 — 2026-08-07

The home page's keyboard and gamepad navigation has been reworked. Rows move
under the cursor instead of the cursor jumping between cards, and every row now
comes to rest in a predictable place.

### Improved

- **Rows scroll smoothly under a held direction.** Continue Watching and Recently Added used to jump a card at a time, and holding an arrow key or the stick could leave the keyboard and gamepad cursor well ahead of the row it was supposed to be moving. The row now follows the cursor continuously, travelling faster the further it has to go.
- **The cursor stops before the end of a row, and the row moves instead.** It used to walk to the last card on screen and stay pinned against the edge for the rest of the list, with nothing to show more titles were coming. It now stops one card short so the next title is always in view, and only reaches the edge when the row genuinely ends.
- **Moving down to a row brings the next one into view.** Stepping from Continue Watching to Recently Added lifts the page far enough to show what is below it, rather than the smallest amount needed to get the card on screen.
- **A row rests in the same place whichever way you reach it.** Arriving at Recently Added from above and returning to it from below used to leave the page at two different positions, so the same row looked different depending on how you got there.
- **Coming Up follows the direction you press.** Its tiles are a mosaic rather than a list, and the arrows now move between them by where they actually sit: Right from the large tile goes to the top of the stack beside it, Down from there to the one below.

### Fixed

- **The cursor is visible as soon as a page loads.** After a reload the outline appeared only once you pressed a key, so nothing showed where you were until you moved.
- **Cards are no longer left partly hidden once a row scrolls.** A scrolled row stopped about a third of a card short, cutting off the card you had just moved to along with its outline.
- **Coming Up no longer pulls the page up as you move across it.** Going from the large tile to a smaller one beside it scrolled the page, because each tile was being framed on its own rather than as part of the section it belongs to.
- **The last row on the home page no longer nudges the page down.** Reaching it scrolled a few pixels further for nothing, since everything below was already on screen.

## v0.115.0 — 2026-08-07

### Improved

- **Posters are the same size everywhere.** A poster in Recently Added on the home page was noticeably smaller than the same poster on the Library page — and at reduced interface scales it was larger instead. Both pages now draw posters at one size, so nothing resizes when you follow **See all** from a row into the library. Home's posters get bigger as a result.
- **Rows show that they scroll.** Continue Watching and Recently Added hold more than fits on screen, but both ended flush with the edge, which read as the end of the row. The next card is now partly visible, so it's clear there's more to the right.
- **Quieter markers in the episode list.** The episode you're up to is marked by its number rather than a coloured bar down the side of the row, which also means it stays visible in spoiler-free mode where the number is the only thing you can read. The watched toggle is a softer green than the solid disc it replaces.

### Fixed

- **The focus outline no longer gets cut off at the bottom of the screen.** Moving the keyboard or gamepad cursor onto a card near the bottom of a page drew its outline right against the edge of the picture, where it was clipped — and on a TV, lost to overscan entirely. Cards now scroll far enough to leave the outline clear of the edge on every page, including inside panels and dialogs.

## v0.114.2 — 2026-08-07

### Improved

- **Pages load a fraction of the artwork they used to.** Every image now asks for a copy sized to the space it's drawn in. The home page was pulling 4K-sized artwork to fill thumbnails a few hundred pixels wide — 44 MB of images to paint a screen that needs under 10 MB. Because the interface waits for artwork before it draws, that weight was showing up as a visible pause on the home page's backdrop. The full-resolution copy is still used where it's actually seen full-screen.
- **Less work on every library change.** Adding, editing, or removing a title used to rebuild the entire pool of backdrop artwork the home, library, and Incoming pages draw from, no matter how large your library. That pool is now capped, and the app prefetches only the three images those pages are about to show instead of every one it might eventually use.

## v0.114.1 — 2026-08-06

### Improved

- **Pages with big casts open faster.** The More info cast list used to send the whole cast to your browser just to show the first two dozen — for a 900-person series that was 1.6 MB of hidden markup every time the panel opened. It now sends only the cards it shows and searches the full cast as you type, so filtering still finds someone billed 300th.
- **Your library uses far less memory.** Title details were stored once per episode rather than once per show, so a large cast or season list was copied into every episode of that show. Storing it once cuts a mid-size library's page data from around 219 MB to 5 MB, and every detail page opens quicker for it.
- **Media search names what the button does.** "Plan download", "Plan it", and "Plan 12 episodes" now all say **Download** — planning is a step on the way there, not what you asked for. Only the plan board, where there's a real proposal in front of you, keeps an approval verb.
- **Fewer confirmations, and the remaining ones work from the couch.** Removing a media directory or a watch-history row no longer interrupts you — both are trivially redone. Refreshing the image cache asks on the button itself. Only **Clear database**, the one action you can't undo, opens a full confirmation. None of them use the browser's own dialog any more, which couldn't be answered with a remote or a gamepad.

### Fixed

- **Continue Watching no longer comes up empty when it shouldn't.** With several finished series sorted ahead of an unfinished one, the row could return nothing at all despite having something to continue.
- **The Reconcile page responds to the keyboard and gamepad.** It looked navigable and wasn't — arrow keys did nothing, with no sign anything was wrong. The tab strip on the Review page had the same fault and is fixed with it.
- **"Track release" no longer appears for films that came out years ago.** It's offered only while a movie is still unreleased, which is the only time there's a release to watch for.

## v0.114.0 — 2026-08-05

### Improved

- **The series page darkens behind the scrolling episode list.** As you scroll, a subtle darkening rises with the content, so episode rows and the show's description stay readable even over bright artwork — including as they pass across the lightest parts of the backdrop. At rest, the artwork shows through untouched.
- **The pinned header no longer flashes or drifts.** The artwork, title, and play controls that stay pinned while the episode list scrolls now blend seamlessly with the backdrop behind them: pinning is instant with no flicker, the imagery no longer doubles or shifts at any window size, and the transition into the pinned state is invisible.
- **Collapsed seasons no longer leave empty space.** A series page with its seasons collapsed now sizes itself to its content instead of reserving a full-height panel of blank space.

## v0.113.0 — 2026-08-05

### Improved

- **Fine-grained interface scaling.** The Interface scale setting in Preferences is now a stepper: adjust the size of the whole interface in 5% steps, anywhere from 70% to 200%, and press **Reset** to return to 100% at any time. Previously only a handful of sizes from 100% up were offered — you can now also make the interface smaller to fit more on screen. Your screen is still sized automatically first; this setting fine-tunes on top, and no combination of settings can shrink the interface into unusability.

## v0.112.0 — 2026-08-05

### New

- **The interface now sizes itself to your screen.** Whatever you're on — a 4K TV, a 1080p monitor, a laptop — Media Centaur shows the same layout at the same apparent size, with nothing to configure. Higher-resolution screens just get a sharper picture. The **Interface scale** setting is now a personal enlargement on top of that automatic size (100% is the designed size), and browser zoom keeps working independently. If you had raised the scale to compensate for a high-resolution screen, a migration in this release resets it to 100% — the automatic sizing now does that job, so things look the same as before.

### Improved

- **The TV series page opens on the season you're watching.** The current season starts expanded with your next episode scrolled into view, instead of a fully collapsed season list.
- **The top of the series page stays with you.** The artwork, title, and play controls now stay pinned while the episode list scrolls beneath them, so Play and your progress are always in reach.

## v0.111.0 — 2026-08-04

### Improved

- **The TV series page no longer drops you into a wall of episodes.** It now opens at the top, with the play controls on the left and the show's description beside them. The Play button names your next episode (by position only — spoiler-free mode holds), and a slim progress line along the bottom edge of the artwork shows how far through the current season you are.
- **Seasons start collapsed.** Each season row shows how much of it remains ("13 remaining", or "watched" with a check). Expand a season to see its episodes as compact one-line rows — number, title, runtime, watched toggle. The small chevron on a row reveals that episode's synopsis and thumbnail when you want them.
- **Show reference details moved to More info.** Network, rating, genres, and language now live on the More info page alongside the credits, keeping the main view focused on watching.

### Fixed

- **Replaying an old episode no longer hijacks the Play button.** Rewatching (or accidentally starting) an episode you'd already seen used to make Play offer the episode right after it — even if you'd watched that one too. Play now skips ahead to your first unwatched episode.

## v0.110.2 — 2026-08-04

### Improved

- **The sidebar now expands when you point at it.** The sidebar rests as a slim icon rail and slides out to show its labels while your mouse is over it — or, with the keyboard or a controller, while the highlight is inside it. Move away and it tucks back out of your way. The **Collapse** button at the bottom now pins it as a rail instead: it never expands, and pointing at an icon shows its floating label. **Expand** switches back, and your choice still persists across restarts.

### Fixed

- **The keyboard highlight no longer flashes white.** On the Incoming page, moving the highlight between entries briefly showed a white border before it settled into blue. The highlight now appears in its final color immediately, everywhere in the app.
- **Tab headers no longer shift as you switch tabs.** The Coming up / Activity / History headers on the Incoming page (and the tabs on the Library page) changed width slightly when active, nudging their neighbors sideways. They now stay put.

## v0.110.1 — 2026-08-03

### Improved

- **Collapsed sidebar icons now show a label when you point at them.** Hovering an icon in the collapsed sidebar brings up a small floating label — Home, Library, Incoming, and so on — that follows smoothly as you move along the rail. Labels also appear when you highlight an icon with the keyboard or a controller, and they position correctly at every interface scale. Previously these labels could be cut off by the sidebar's edge and never appeared.

## v0.110.0 — 2026-08-03

### New

- **Tracked titles without a date now live in the Coming up list.** Shows on hiatus and movies with no announced date used to be a line of plain text you couldn't do anything with. They're now real entries at the end of the list, tucked behind a "Not scheduled yet" line — click it to show them, and click any of them to manage the title like any other entry.

### Improved

- **Coming up entries open the same kind of window as everything else.** Clicking an entry used to slide a panel in from the right — the only place in the app that did. It now opens a centered window, the same as downloads, with the next release shown first, the auto-grab switch, the full release timeline, and recent activity. The window has its own address, so refreshing keeps it open and the back button closes it.
- **The "Armed" label is gone.** A release that will be grabbed automatically now says **Will grab** — no app-specific vocabulary to learn. The same wording now appears everywhere the status shows up.
- **History starts with what's recent.** The History tab now opens showing the past week. If your week was quiet it automatically widens to the past month or quarter so the view is never nearly empty, and **Show older** still walks back through the full archive. Filters and search cover everything, as before.

## v0.109.0 — 2026-08-03

### Improved

- **The History tab groups your download history under date headers.** Entries on the Incoming page's History tab now sit under Today, Yesterday, This week, and month headings — you can scan to "what landed last week" instead of reading each row's timestamp.
- **A long history loads in pages.** The tab shows the 50 most recent entries and a *Show older* button at the bottom reveals more. The Failed / Cancelled / Succeeded filters and the title search always cover your entire history, not just the entries on screen — searching brings back matches from any point in the past.

## v0.108.1 — 2026-08-02

### Improved

- **Page backdrops now start off.** The *Library backdrop* and *Incoming backdrop* preferences default to off on new installs — the ambient artwork appears only once you turn it on in Settings → Preferences. A migration in this release keeps whatever your install shows today: existing setups keep their backdrops (and any toggle you've already set) unchanged.

### Fixed

- **Pages no longer stretch past the screen at interface scales above 100%.** With the scale at 150% or higher, every page grew taller than the viewport — a stretch of blank space below the content and a scrollbar that never went away. Pages now fit the screen exactly at every scale step, and full-height surfaces like the setup screen, the console drawer, and dialog windows size themselves to the real screen height.

## v0.108.0 — 2026-08-02

### New

- **The Incoming page is now search-first.** The page opens straight into "What do you want to watch?" — and answers land in the page itself, not in a floating panel. Results from a title search appear right below the box; clearing the query is the only dismissal.
- **Three tabs organize everything below the search.** *Coming up* is your release calendar, *Activity* is what's moving right now (approved plans and their downloads), and *History* is the open archive of everything that finished — filter it by Failed, Cancelled, or Succeeded, or search it by title. The page opens on the tab that matters: Activity while something is in flight, Coming up otherwise.
- **Choose which pages wear artwork.** Settings → Preferences has two new toggles — *Library backdrop* and *Incoming backdrop* — for the ambient artwork behind each page. Both start on, and the darkened depth behind the content stays either way.
- **The interface scales up to 200%.** Interface scale gains 175% and 200% steps for reading from the couch. The ladder now starts at 100% — the old 80% and 90% steps are gone, and if you had one set it becomes 100%.

### Improved

- **Search results say what picking them does.** A title that isn't out yet offers *Track*; a released one offers *Plan* — and chips above the results narrow them to upcoming or released titles.
- **The "Needs attention" area became a small warning sign beside the tabs.** Storage and search-setup trouble shows as one tinted glyph — details on hover, gone entirely while everything is healthy.
- **The Incoming backdrop reaches deeper into the page,** with the darkening starting higher so the search area sits on settled dark. The Settings page's background darkening is gentler too — no more hard band across the lower half.
- **The download plan window is less cramped,** and a pursuit's header presents its search queries more clearly.

## v0.107.0 — 2026-08-01

### New

- **Open your download client from inside Media Centaur.** Settings → Acquisition now links straight to qBittorrent's and SABnzbd's own web interfaces once a URL is configured, and a failed download's detail view offers the same link — one click to the client's full job log.

### Improved

- **When SABnzbd can't repair a download, you now see exactly why.** A usenet download whose repair fails ("Repair failed, not enough repair blocks") used to surface as a generic "download client reported an error" and then quietly vanish as the search moved on. Now the pursuit shows SABnzbd's own message word for word, tells you a different release will be tried automatically, and keeps the reason on the pursuit's timeline — so you can always look back and see why a release was abandoned.

## v0.106.1 — 2026-08-01

### New

- **A "Needs attention" area on the Incoming page.** The storage warnings now share one section that also watches your search setup: it tells you when Prowlarr can't be reached, or when your indexers are sitting out after failed searches — and when they'll retry. It only appears when something actually needs you; a healthy system shows nothing.

### Improved

- **An empty search no longer pretends to be an answer when your indexer was down.** Prowlarr reports an empty search both when nothing exists and when its indexers are temporarily disabled after failures — the two used to look identical, so a title with plenty of releases could show "not available right now". The plan now says availability couldn't be checked, points at the indexer trouble, and doesn't remember the empty result as if it were real — press Search again once things recover.
- **A sustained search outage shows up on the Status page** as an acquisition issue, and clears itself when the indexers come back.

## v0.106.0 — 2026-07-31

### New

- **When nothing matches your quality preference, the plan now shows you what does exist.** Instead of a bare "not available", the plan board tells you lower-quality releases are out there and lets you look through them and grab one — just for that title, without changing your preference.
- **Track a title without downloading anything.** The episode picker has a new "Track only" button and the movie confirmation has "Track release" — both follow the title's future releases and hand you back to the page, no downloads started.

### Improved

- **The download planner keeps the title's artwork through every step.** Picking a movie already dressed the confirmation in its backdrop; now the whole flow follows suit — the loading view shows the title you picked immediately, the episode picker wears the show's backdrop and logo, and the plan board keeps the artwork instead of dropping back to plain text. Draft plan rows on the Incoming page show the title's artwork too.
- **Tracking suggestions live in the search box now.** Click into the empty search field (or the "Track something" card) and shows from your library you aren't tracking yet appear as one-click Track cards. The separate "Track New Releases" window is gone — searching and tracking are one surface.
- **Release details read the same everywhere.** Quality, size, and seeders now use one format across the plan board, the release pickers, and release search — and seeder counts are color-coded, so a dying release stands out before you grab it.
- **Draft plans open with a click anywhere on the row**, not just on a button.
- **The tracked-title panel shows the title's artwork** in its header.

### Fixed

- **The search results panel no longer slides under the sidebar.** On smaller windows part of the spotlight poster could be hidden behind the navigation; the panel now stays clear of it.
- **Movie releases that used to slip through the net now land.** Titles with apostrophes, releases tagged with a slightly different year than the movie's official one, and releases carrying a country tag (matching the movie's origin country) are all recognized now.
- **Movie years come from the film's earliest release anywhere in the world**, not just its US date — so search and matching agree with how releases are actually named.

This release includes two small database migrations; they run automatically on first start after updating.

## v0.105.2 — 2026-07-27

### Fixed

- **TV show pages now show the year the show first aired.** The info line under a show's title (next to the season count and status) was missing the original airing year. Movie collections now show their release year on this line as well.

## v0.105.1 — 2026-07-26

### Fixed

- **Movies that belong to a collection now import with their full details.** Cast and crew, genres, status, and tagline were silently dropped when a movie was imported as part of a collection (a trilogy, an anthology), leaving the More info view without a cast list. New imports capture everything.

### Improved

- **"Refresh movie credits" repairs affected titles.** The maintenance action in Settings now restores the missing details — cast, crew, genres, and more — for collection movies imported by earlier versions. If a movie's More info view looks sparse, run it once.

## v0.105.0 — 2026-07-25

### New

- **A redesigned title search on the Incoming page.** Search results now open in a wide panel that floats over the page instead of pushing everything down. The best match is previewed in a spotlight — large poster, year, and a short description — and pointing at (or navigating to) any other result previews it the same way, labeled "Result 4 of 20", so you can be sure you've found the right title before you commit. The panel keeps itself on screen: results scroll inside it, the page behind stays put, and clicking anywhere else dismisses it.

### Improved

- **Quieter search result rows.** Results list their type as plain text ("Movie · 2003") instead of a colored badge on every row, so the list is easier to scan.
- **The Incoming page is centered on wide screens** instead of hugging the left edge next to the sidebar.

### Fixed

- **Movie years now come from the film's earliest release.** A re-release or festival date no longer shifts which year a movie shows during search and matching.
- **The "Track something" card on the Incoming shelf accepts clicks on its whole surface**, not just part of it.

## v0.104.1 — 2026-07-24

### New

- **Delete a pending item's file from Review.** You can now remove a pending review item's file or folder directly from the Review screen, instead of hunting it down on disk.

### Improved

- **Clearer status for usenet downloads.** While SABnzbd is still fetching a download's details from your indexer — before any media has actually started transferring — the card now reads "Fetching NZB…" instead of jumping straight to "Downloading" with a percentage that wasn't really moving yet.

### Fixed

- **Cancelling a usenet download now removes it for good.** A failed or completed SABnzbd download listed under "Other downloads" could reappear every time you clicked cancel — the delete never reached your download client's history. Cancel-and-delete now clears it properly.
- **Deleted titles stay deleted.** A library rescan could quietly bring back titles you'd removed. They now stay gone.
- **Removing an episode's file cleans up after itself.** Deleting an episode's file no longer leaves a stale, unplayable entry behind in the library.
- **Files changed while the app was off are reconciled at startup.** A timing race between startup and the file watcher could skip the first reconciliation pass, so changes made while Media Centaur wasn't running might be missed until later. Startup now retries until the watcher is ready.

## v0.104.0 — 2026-07-20

### Improved

- **Screens open instantly.** Moving between the library, the status page, and other views now paints right away — the first screen's artwork, the sidebar badges, and the counts are ready as the page appears instead of popping in a moment later.
- **The status page paints immediately.** Its panels render from a cached snapshot the instant the page opens, rather than filling in one query at a time afterwards.
- **More subtitle languages are recognised.** The subtitle-language detector now covers a wider set — Estonian, Croatian, Icelandic, Serbian, Slovak, and others — so sidecar and embedded tracks in those languages are labelled correctly instead of showing as unknown.

### Fixed

- **Usenet-only setups are recognised as having a download client.** If you configured only SABnzbd with no torrent client, the setup guide's download-client step could stay stuck and the status board could show a spurious qBittorrent connection error. Media Centaur now checks whichever client you actually configured.
- **Release dates no longer go stale overnight.** A release due today could keep showing as upcoming — or a just-aired one keep an old label — until a background sweep caught up sometime after midnight. Whether a release has aired is now worked out live from its air date, so the calendar and "Coming up" are always current. This release includes a small database migration to drop the old stored flag.
- **The app refreshes when you come back to it.** After the window or tab had been in the background, returning to it now reconnects and re-syncs the view instead of occasionally showing stale content until you reloaded by hand.

## v0.103.1 — 2026-07-11

### Fixed

- **Movies with two release dates no longer promise two downloads.** A movie tracked with both a digital and a physical date showed "Auto-grabbing" on each date. Media Centaur grabs a film once, at its earliest available date — the later date now reads "Grabs if still missing" and only comes into play if the earlier grab found nothing by the time it arrives.

## v0.103.0 — 2026-07-11

### New

- **Upcoming and Downloads are now one page: Incoming.** Everything arriving in your collection lives in one place — a search box to add or plan titles, a "Coming up" shelf of what you're tracking, your live downloads, and what recently landed. Old `/upcoming` and `/download` links and bookmarks redirect automatically.
- **The page works without an indexer.** Previously the Downloads page was hidden until Prowlarr was set up. Incoming is always there: without an indexer it's a release forecast — search for a title and track it — and the download features appear once Prowlarr and a download client pass their connection tests.

### Improved

- **One card per title on the shelf.** A show with several episodes coming, or a movie with more than one release date, shows one card carrying its next release — click it for the full timeline. Past six titles, "Show all" grows the shelf in place.
- **Downloading something? The shelf shows it.** A card being grabbed right now carries an "In pursuit" pill with live progress — click the pill to jump straight to the download below.
- **Recently landed replaces the History drawer.** The newest finished downloads sit openly at the bottom of the page; "View all" expands the same section into the full archive with failed/cancelled/succeeded filters and a title search.
- **Storage moved out of the way.** Free-space now sits quietly at the bottom of the page — a per-drive card when space runs low, a single line otherwise.
- **The Review sidebar entry only appears when there's work.** One entry covers both identity review and episode mapping, badged with the total.
- **The built-in guide reflects all of this** — the tour, acquisition setup, and release-tracking chapters describe the new page.

## v0.102.0 — 2026-07-11

### New

- **Usenet downloads via SABnzbd.** Media Centaur can now grab releases over usenet alongside torrents. Point it at your SABnzbd server in Settings → Download Clients and searches will use whichever client fits each release — the Downloads queue shows torrent and usenet activity side by side, including SABnzbd's post-processing stages (verifying, repairing, extracting), and failed usenet grabs move on to the next release automatically.
- **See a file's technical details on the title page.** The More info pane now shows what your copy actually is — resolution, video codec, audio format, and subtitle languages — probed from the file itself. Existing libraries are scanned once in the background after updating.

### Improved

- **Adding a movie now shows a proper preview.** When you pick a movie from search, the confirmation step presents it the way the library would — full backdrop, tagline, cast, and key facts — so you can tell at a glance it's the title you meant, before anything downloads.
- **The Downloads free-space readout stays current.** Available disk space now refreshes every 30 seconds while you're on the page instead of only when it loads.

### Fixed

- **Files waiting in Review no longer import themselves.** A file whose match wasn't confident enough for automatic import could be queued for your review and then imported anyway seconds later — leaving the same title in your library *and* stuck in the Review queue. Uncertain matches now genuinely wait for your decision.
- **Renamed and moved files are picked up reliably.** Moving or renaming a file inside a watched media folder is now detected as such, instead of occasionally being missed until the next full scan.
- **No more stray "connection lost" pop-ups.** The disconnect notice now appears only when the connection is actually interrupted.

This release includes a database migration; it runs automatically on first start after updating.

## v0.101.2 — 2026-07-06

### Improved

- **Titles finish the moment the credits roll.** When a file has a chapter marking its closing credits, Media Centaur now counts it as watched as soon as you reach that chapter — so a movie with a long credit roll registers as finished when the story ends, instead of waiting for the credits to play out. Files without a credits chapter are unchanged (still marked watched at 90%).

### Fixed

- **"Mark watched" now updates right away.** Marking an episode or movie watched during or just after playback took effect immediately instead of only after a page reload.

## v0.101.1 — 2026-07-05

### Fixed

- **Continue Watching now updates the moment you finish a show.** Previously a finished title could linger in the Continue Watching row until you reloaded the home page. It now drops out immediately when playback completes.
- **The History section no longer springs open on its own.** Opening a download from a link no longer forces the History disclosure open when you didn't ask for it.

## v0.101.0 — 2026-07-02

### New

- **See your free space right on the download screen.** The Downloads page now shows how much room is left on the drive your downloads land on, so you can tell at a glance whether a grab will fit. It stays quiet when space is healthy — a single line under the title — and only opens into a full per-drive breakdown when a drive is running low or you have more than one.

### Improved

- **A cleaner Downloads header.** Trimmed the redundant status lines so the page leads with what matters: search and your active downloads.
- **History remembers whether you left it open.** The download History section's collapsed/expanded state now sticks as you move between pages instead of resetting every time. It still starts collapsed the first time.

### Fixed

- **The Upcoming page no longer marks a movie as "in your library" when it isn't.** A movie you were only tracking could be wrongly flagged as owned once its release date passed; now only movies actually in your library are marked.
- **Watch progress updates live again while a video plays.** Restores the on-screen progress that ticks up as you watch — a change in the previous release had deferred it until you closed the player.

## v0.100.0 — 2026-06-30

### Changed

- **Library progress no longer ticks live during playback.** While a video is playing, watch progress now updates once when you close the player instead of creeping forward continuously in the background. Your position is still saved throughout playback — only the on-screen refresh is deferred. This reduces UI churn while you watch.

## v0.99.9 — 2026-06-29

### Fixed

- **Cancelling a search plan while it's still running no longer records a false error.** If you walked away from a plan mid-search, the app could log it as a crash and surface a spurious issue on the Status page. Cancelling now finishes quietly, the way it should.
- **Transient indexer timeouts and the startup "waiting for mount" message no longer show up as Status-page issues.** A brief indexer hiccup that the app recovers from, and the normal wait for a drive to mount at startup, are momentary and self-correcting — they stay in the log but no longer raise standing issues. The Status page keeps reflecting only what genuinely needs your attention.

## v0.99.8 — 2026-06-29

### Fixed

- **Transient network retries no longer show up as issues on the Status page.** When a metadata lookup or indexer search briefly times out and is automatically retried, the app recovers on its own — that recovery is no longer logged as a standing issue. The Status page now reflects only conditions that genuinely need your attention, not momentary hiccups that already resolved themselves.

## v0.99.7 — 2026-06-26

### New

- **Episode Mapping for downloads that number episodes differently.** Some shows — split-cour anime especially — are listed as one long season, while releases package a later run as its own "Season 2." When a download's episode numbering doesn't line up with the show's episode list, the files now wait in a new **Mapping** screen (in the sidebar) instead of creating a phantom season. Media Centaur proposes where each file belongs; you confirm or adjust, and they link to the correct episodes.

### Fixed

- **Clicking an episode's remaining time no longer marks it watched.** In the show detail view, the "X remaining" and duration text beside an episode is now informational — clicking it plays the episode. Only the status circle toggles watched.

This update adds a small database table for the mapping queue and applies the change automatically on launch.

## v0.99.6 — 2026-06-23

### Fixed

- **A season pack no longer makes a show look finished when a later run is still missing.** Some shows air in multiple runs (cours) months apart but are listed as a single season, so a "Season 01 COMPLETE" pack is often only the first run — encoded before the later episodes aired. Media Centaur now checks each release's publish date against every episode's air date and won't credit a pack with episodes that aired after it was released. The remaining episodes stay wanted instead of being silently treated as done, which previously left the download stuck and the show permanently incomplete.

### Improved

- **Acquisition searches the right way for a later run.** When episodes from a later run are still missing, the plan searches for them directly — by episode range and by ordinal (for example "2nd Season"), rather than re-finding the first-run pack — and puts any matching release on the plan as an offer for you to approve. Later-run release names vary too much to grab automatically, so you stay in control.

This release includes an automatic database migration (a new field on download plans). It runs on first launch; no action is needed.

## v0.99.5 — 2026-06-19

### Fixed

- **Fixed a crash that could interrupt playback while downloads were running.** Under heavy download activity the database could reject a write and crash the watch-progress tracker; transactions now wait their turn instead of failing, so playback keeps tracking through busy periods.
- **Fixed grabs that silently failed for older planned releases.** When a planned release had been waiting long enough for its search result to expire, sending it to the downloader could fail with an unhelpful error. The information needed to grab it is now stored on the plan, and a clear message is shown if it's ever genuinely missing.

This release includes a database migration, applied automatically on update.

## v0.99.4 — 2026-06-18

### Fixed

- **The "Update now" button is now reachable with a keyboard or gamepad.** On the Settings → System page, the collapsed "Prefer the terminal?" section was trapping keyboard and controller navigation — its hidden contents formed an invisible wall you couldn't move past, so you couldn't reach the update controls without a mouse. Navigation now skips hidden controls inside any collapsed section, on every page.

## v0.99.3 — 2026-06-18

### Fixed

- **Subtitles no longer switch themselves off between episodes.** When you watched a show with a foreign-language audio track (anime, foreign films), the player could quietly remember "subtitles off" for the whole series — so the next episode started with subtitles disabled, and turning them back on inside the player didn't seem to work. The player was misreading its own startup as a deliberate "subtitles off" choice. It now waits until the file is fully loaded before learning your track preferences. If a show already got stuck this way, reset its language preference from the show's detail page (or it will correct itself the next time you turn subtitles on and keep watching for a few seconds).

## v0.99.2 — 2026-06-18

### New

- **Pack threshold setting (Settings → Acquisition).** Choose how much of a season or series you have to want before Media Centaur grabs the whole pack instead of individual episodes. Defaults to 75% — "most of it."

### Fixed

- **Picking one episode no longer downloads the whole series.** When you asked for a single episode (or just a few), the planner could grab a complete-series or season pack to cover it, pulling far more than you wanted. It now sizes the grab to what you actually picked: individual episodes for a sparse choice, a pack only when you want most of what it contains. When the only release covering an episode is an over-broad pack, the plan offers it as a one-click choice rather than grabbing it for you.
- **Modal windows no longer run off the screen at larger interface scales.**

Includes an automatic database migration.

## v0.99.1 — 2026-06-17

### Fixed

- **The home page hero no longer fills the whole screen at larger interface scales.** With Interface scale set above 100%, the featured title's artwork could grow past the viewport and push Continue Watching below the fold. It now stays correctly sized at every scale.
- **A tracked show is no longer marked as acquired when the download didn't actually contain the episode you were waiting for.** A grab that delivered different episodes than requested — for example a season pack covering an earlier run of episodes — could be treated as complete even though the wanted episode never arrived, leaving it stuck. An episode now only counts as acquired when that exact episode is present in your library.

## v0.99.0 — 2026-06-17

### New

- **Interface scale.** Resize the whole interface to taste — handy from across the room or on a high-DPI display. Pick a scale from 80% to 150% under **Settings → Preferences**; the change applies instantly, no restart.

## v0.98.3 — 2026-06-16

### Improved

- **Multi-episode pursuits now work through episodes in season and episode order.** When a single pursuit covers several episodes, Media Centaur orders its searches and grabs in airing order — season 1 before season 2, episode 1 before episode 10 — instead of the order the releases happened to be picked.

## v0.98.2 — 2026-06-16

### New

- **A "Customizing mpv" chapter in the guide.** Media Centaur ships an optional mpv setup — a track menu, a Skip Intro button, and tuned playback and audio settings — and this chapter covers what it offers, how to install it and keep it current, how to tame loud-then-quiet audio, and which external mpv plugins pair well with it.

### Fixed

- **Code blocks in the guide render cleanly** — no stray blank line or indentation at the top of a command block.

## v0.98.1 — 2026-06-16

### Improved

- **The in-app guide is restyled and much bigger.** It now matches the rest of the app — it lives in the main layout alongside the sidebar, reads in a clean glass panel with comfortable line length, and is fully navigable by keyboard and gamepad. New chapters cover setting up acquisition (Prowlarr and a download client), a complete settings reference, naming your files for clean matches, and running a large library.

### Fixed

- **The Upcoming page no longer shows duplicate entries.** A timing issue in release tracking could record the same upcoming release twice, so a show could appear repeated down the page. The duplicates are cleaned up and prevented from coming back. This release includes a database migration that removes any existing duplicates when you update.

## v0.98.0 — 2026-06-16

### New

- **An in-app guide.** Open it from Settings → System for a book-style walkthrough of how Media Centaur works, chapter by chapter — from how files are identified to how downloads are tracked, plus how to read the Console and Status page when something's off. It's written to help you get more out of features you may not be using yet, like what configuring ffprobe unlocks.

### Improved

- **Spoiler-free mode now hides more.** Unwatched episodes blur their thumbnail and title, not just the description, so nothing gives away what happens next.
- **Status messages dismiss themselves.** Toasts now fade out on their own with a smooth exit instead of lingering until you close them.

### Fixed

- **Subtitles no longer turn on over audio you understand.** Many releases mislabel a full dialogue subtitle track as "forced," which used to switch it on automatically. Media Centaur now distrusts that mislabel and selects the right track itself, so you stop getting full subtitles burned over audio you can already follow.

## v0.97.2 — 2026-06-15

### Improved

- **Faster library startup on large collections.** The detail-view cache now warms itself in a fixed handful of database queries instead of querying once per title. On big libraries this removes a burst of redundant work at launch, so the app is ready sooner and stays lighter on resources.

## v0.97.1 — 2026-06-15

### Fixed

- **Aligned the collapsed sidebar icons.** When the sidebar is collapsed, the lower navigation icons (Downloads, Status, Review, Settings) now sit centered like the rest instead of drifting to the left edge.

## v0.97.0 — 2026-06-15

This release is mostly internal: a large, behavior-preserving cleanup of the codebase that makes future changes faster and safer, plus a few reliability fixes carried along the way.

### Fixed

- **More reliable auto-start status across platforms.** The app no longer assumes a specific operating system when reporting whether it's set to launch on login, so the setting reads correctly everywhere.
- **Fewer rare crashes from unexpected values.** Hardened a handful of internal lookups so a malformed link, a blank field, or an unusual stored id can no longer trigger an error page.

### Improved

- **Better recognition of episode ranges.** Releases and filenames that use an en-dash to denote a span of episodes (for example `S01E01–E03`) are now matched correctly when tracking what a download covers.

## v0.96.0 — 2026-06-14

### Fixed

- **The Upcoming page no longer stretches its featured release across very wide screens.** On ultrawide and full-width displays the top "next release" artwork could blow up to an oversized, blurry banner. The page now keeps its content at a comfortable, sharp width while the ambient background still fills the screen.

## v0.95.6 — 2026-06-14

### Improved

- **A refreshed first-run setup tour.** The setup tour now matches the rest of the app — the Media Centaur logo up top, a clear step progress bar, and a clean card over the same subtle backdrop. Each step is far more concise: a one-line description plus a short "what you'll need" checklist instead of long paragraphs, with a single at-a-glance status for each piece. The media-directories step now makes it obvious you can add several folders.
- **Full keyboard and gamepad navigation in the setup tour.** You can now run the entire first-run setup with a controller or the keyboard — arrow through each step's fields and buttons, and press the select button to act. Previously the tour was mouse-only.

## v0.95.5 — 2026-06-14

### Improved

- **A cleaner, easier-to-read Settings page.** Settings now opens with a large title over the same subtle backdrop as the rest of the app, and the Library section has been reworked for readability — consistent headings, tidier rows, and far less wordy descriptions so the controls stand out.

### Fixed

- **Keyboard and gamepad navigation no longer gets stuck on unavailable buttons.** A button that's temporarily greyed out (like an "Add" button waiting for you to type a path) could trap the cursor and block you from reaching the controls below it. Navigation now skips over unavailable buttons.

## v0.95.4 — 2026-06-14

### Improved

- **Bonus features are now tracked on disk like everything else.** Each bonus feature is linked to its file, which means moving your media to a new drive now relinks bonus features too (instead of leaving them behind), and the app no longer re-checks every bonus feature against the metadata service on each startup — startups are quieter and do less redundant work. Existing libraries are upgraded automatically in the background on the next launch.

## v0.95.3 — 2026-06-14

### New

- **Bonus-feature names now repair themselves.** Bonus features whose names were left blank or wrong by an earlier naming bug (for example, a folder called "Web Previews") are corrected automatically the next time the app starts — no action needed. The same repair is also available on demand under Settings → Library maintenance → "Re-derive bonus-feature names", which shows how many names are currently blank. The repair re-reads names from the file on disk only, so it never contacts the internet and is safe to run anytime.

## v0.95.2 — 2026-06-14

### Fixed

- **Bonus content named "Web Previews" no longer shows up blank.** Extras stored in a folder called "Web Previews" (or files starting with "[Web Preview]") were being imported with no title, leaving rows of empty dashes on a show's detail page. The importer was mistaking the word "Web" for a video-quality tag and discarding the rest of the name. Extra titles are now left intact, and an extra can never be imported without a name. Existing blank extras are corrected by re-scanning the affected show.

## v0.95.1 — 2026-06-14

### New

- **Jump to a day from the Upcoming calendar.** Click a day that has a release in the mini calendar and the timeline scrolls straight to it. Days with nothing scheduled are no longer clickable, so a click always lands on something.

### Improved

- **The Upcoming page is now fully navigable by keyboard and game controller.** Move through the release timeline, the mini calendar, and the tracked-titles list, and open any title's details — all without the mouse. The page previously didn't respond to key or controller input.
- **The Upcoming heading now lines up with the Library and Downloads pages** for a consistent layout as you move between them.

### Fixed

- **The Library now shows a clear "no matches" message** when a search filter excludes every title — with a one-click way to clear the filter — instead of a blank grid.

## v0.95.0 — 2026-06-14

### Improved

- **Graduated prominence on the Upcoming page.** The Upcoming timeline now scales each release by how soon it arrives — the nearest release shows as a full-width hero, the next as a smaller feature banner, and everything else as compact rows. Two big releases no longer stack as equal giants and bury the rest of the list.
- **Dismiss a finished search on the Downloads page.** A release search that finished or was interrupted used to linger with only a Retry option. There's now a quiet **Clear search** link in the search area to end it, so an interrupted search is no longer a dead end.

### Fixed

- **The episode list no longer disappears from a TV series after you close the player.** Closing the player while a series detail panel was open could leave the panel showing the cover art and Play button but with its seasons and episodes gone. The series view now keeps its full episode list when it refreshes.
- **Upcoming no longer shows phantom or stale entries.** A title whose download was cancelled long ago no longer reads as if it's still downloading, and a movie's past theatrical date no longer sticks at the top of the timeline as if it were releasing today — the upcoming digital date now carries the title instead. The in-progress label on an active grab now reads **Grabbing** rather than Downloading, which is honest for the whole search-and-download process.

## v0.94.1 — 2026-06-14

### Improved

- **Upcoming page polish.** The Upcoming page now carries the same ambient backdrop as the rest of the app, and the mini-month calendar lines up cleanly with the top of the timeline for a more balanced layout.

## v0.94.0 — 2026-06-14

### Improved

- **A redesigned Upcoming page.** Upcoming is now a time-first forecast — a clean timeline of what's coming and when. The nearest releases show large with cover art and a countdown; everything further out is a tidy row, grouped by Today, This week, Next week, and beyond. A quiet mini-month calendar sits alongside for a month-at-a-glance overview, and titles you track that have nothing scheduled yet collect in their own list so they're never lost.

- **Clearer status at a glance.** Every release says plainly what the app will do: **Auto-grabbing** when it will fetch automatically, **Downloading** (with a tap-through to the Download page) while it's being acquired, **In your library** once it lands, and **In theaters** for a movie's theatrical date — shown for anticipation, since the app waits for the digital release to grab. A movie with both a theatrical and a digital date now appears twice, each clearly labelled. When Prowlarr isn't set up, Upcoming stays a clean informational forecast with no download promises.

- **A per-title detail panel.** Click any release to open its detail — switch auto-grab on or off for that one title, see its full release timeline and recent activity, or stop tracking it.

- **Full keyboard and gamepad navigation.** The Upcoming page is now fully navigable without a mouse.

## v0.93.0 — 2026-06-13

### New

- **Upgrade existing artwork when you change the resolution.** Changing Settings → Pipeline → Artwork resolution now re-downloads your existing background artwork (backdrops) at the new resolution automatically, instead of only applying to artwork fetched from then on. There's also a **Re-fetch backdrops** button under Settings → Danger Zone → Library Maintenance to do it on demand. Only backdrops are re-fetched — posters and thumbnails are left alone — and the old cached copies are cleared to reclaim disk space.

## v0.92.0 — 2026-06-13

### Improved

- **Faster page loads with no loss of quality.** Pages that show artwork in small tiles — most noticeably the Upcoming calendar — now load a right-sized version of each image instead of decoding the full-resolution master. This removes the brief pause you could see when moving onto the Upcoming page, and applies across the library grid, poster rows, the status overview, continue-watching, and detail thumbnails. Full-screen background artwork is untouched, so nothing looks softer.
- **Sharper 4K background artwork.** Backdrops are now downloaded at full 4K resolution (3840×2160) so full-screen background art is crisp on 4K displays.

### New

- **Artwork resolution setting.** Settings → Pipeline now has an "Artwork resolution" choice: **4K** for the sharpest background art on high-resolution displays, or **1080p** for smaller downloads on 1080p displays or systems with limited disk. The setting applies to newly downloaded artwork; existing artwork keeps its current size until it's refreshed.

## v0.91.2 — 2026-06-13

### Fixed

- **Keyboard and gamepad navigation no longer loses focus on the Downloads page.** Moving the highlight onto Downloads with arrow keys or a controller used to jump the cursor straight into the search box, taking it away from the menu. The search box now only grabs focus automatically when you're using the mouse.

## v0.91.1 — 2026-06-13

### New

- **Drive the Status page from the couch.** Keyboard and gamepad navigation now works across the whole Status page: move through the subsystem tiles with the arrow keys or d-pad, open a subsystem's details with Select, and step through its incidents, retention, and logs from there. Back returns you to the tiles, and Left from the edge reaches the sidebar. The "navigation coming soon" hint is gone.

## v0.91.0 — 2026-06-13

### New

- **Drive the Downloads page from the couch.** Keyboard and gamepad navigation now works across the whole Downloads page: move through the search box, draft plans, active downloads, and history with the arrow keys or d-pad, open a download's detail view with Select, and dismiss it with Back. The "navigation coming soon" hint is gone.

### Improved

- **The Downloads search box plays nicely with navigation.** Typing works the moment the page opens; press Escape to step out of the search box and navigate, press Escape again to clear what you typed. The Clear button (Backspace / Y) empties the search box — or the History filter — from anywhere on the page.
- **Confirmation dialogs respond to the controller.** "Cancel download?" and "Discard plan?" prompts can now be answered with Select and dismissed with Back, even when they appear on top of a detail view.

## v0.90.8 — 2026-06-12

### Improved

- **Status page issues now point at the right subsystem.** When something crashes, the resulting issue is filed under the subsystem whose code actually failed (Downloads, Library, Playback, …) instead of everything piling up under System. The System tile is now reserved for genuine platform-level problems.
- **Cleaner numbers on the Status page.** Sizes like memory and database footprint now read as "184 MiB" instead of "184.3 MiB" — small values keep a decimal where it matters.

### Fixed

- **Harmless network timeouts no longer appear as issues.** A client briefly stalling mid-request (a TV browser dropping a connection, for example) was being recorded as an open error on the Status page. It's connection housekeeping, not a fault, and is no longer reported.
- **Development activity no longer leaks onto the Status page.** If you run a development copy of Media Centaur alongside your installed one, its crashes and restarts no longer show up as issues — including a false "did not shut down cleanly" warning that could appear every time the development copy started.

## v0.90.7 — 2026-06-12

### Fixed

- **The library's "On disk" size is now accurate.** Files added before recent versions were missing their recorded size, so the Status page could report a fraction of your library's true footprint. Library scans now fill in the missing sizes automatically — the figure corrects itself on the first scan after updating.

## v0.90.6 — 2026-06-12

### Improved

- **Episode files named "Episode 01" now match automatically.** Some releases name their files `Show Name - Episode 01 - Title.mkv` with the season only in the folder name, instead of the usual `S01E01` style. These files previously landed in Review as unmatched; Media Centaur now reads the season from the folder and files each episode under the right show.

### Fixed

- **Long season lists no longer overflow the planning modal.** Season capsules now wrap onto multiple lines.

## v0.90.5 — 2026-06-12

### Improved

- **The update card now gives a real next-check time.** With a short check interval (say, every 15 minutes), the card used to say "next check in less than an hour" — technically true, entirely unhelpful. Waits under an hour now read as "in about N minutes".

## v0.90.4 — 2026-06-12

### Fixed

- **Media search no longer gets stuck on "Planning" forever.** Some indexers return release titles with garbled text encodings; one bad character could crash the planning run behind the scenes, leaving the plan spinning at "Planning" with 0 releases found even though the search succeeded. Titles are now cleaned up safely, and if planning ever hits an unexpected error it reports the problem on the plan card instead of spinning forever.

## v0.90.3 — 2026-06-12

### Improved

- **Big shows roll up into seasons in the download details.** A pursuit covering a whole series used to list every episode as its own row — a wall of nearly identical lines. Episodes now group under collapsible season headers that show the part you actually want at a glance: how many are landed, whether any need a decision, and which release covers the season. Seasons with something needing attention start open; the rest stay tidy.

### Fixed

- **Download history no longer repeats itself.** A pursuit's history could fill with pages of identical entries — dozens of "Download started" lines and endless "health warming_up → nil" rows for a single download. One download event is now recorded once, the cryptic wording is gone ("Health starting", "State downloading → processing"), and existing histories are cleaned up automatically: a one-time migration collapses the old duplicates, so big pursuits read as the handful of real events they were.

## v0.90.2 — 2026-06-12

### Improved

- **The Downloads page refreshes immediately when opened.** Download activity used to come from a cached snapshot that could be up to 30 seconds old; opening the page now checks the download client right away.
- **The Status page shows real download-client health.** The Downloads tile now distinguishes a single failed check ("Retrying…") from a genuine outage ("Offline", with how long it has been down).

### Fixed

- **No more false "Download client offline" warnings.** The Downloads page could flash "Download client offline — last update 7s ago" while the client was running fine, because it judged the connection by the age of the last status snapshot instead of by actual failures. Connectivity is now graded from real poll results: a single hiccup stays quiet, and the warning appears only after consecutive failed checks — and tells you how long the client has actually been unreachable.

## v0.90.1 — 2026-06-12

### Improved

- **Issues on the Status page now have readable titles.** Instead of raw error text like `[System] ** (Bandit.HTTPErro…`, each issue leads with what actually broke — the crashing component and a plain description, e.g. `Bandit.HTTPError: Read timeout`. Existing issues pick up the new titles too.
- **Crash details are readable everywhere.** Some internal crash reports used to appear as raw data structures in the Console and in issue details; they now render as normal, readable error text.

### Fixed

- **Data retention rows no longer squeeze their labels.** In a subsystem's Data retention panel, a long sweep summary could crush the policy name into a one-word-per-line sliver; the summary now moves to its own line instead.

## v0.90.0 — 2026-06-12

### Improved

- **Watch directories are now media directories.** The folders Media Centaur scans for your films and shows are called *media directories* everywhere — Settings, the setup tour, and the Status page. Nothing to do on your side: the update renames everything automatically, and if your config file still says `watch_dirs`, that keeps working too.
- **Subsystem pages on the Status screen got a redesign.** Each subsystem's drill-in now leads with the story of what it's been doing, with status, data retention, and technical detail in a quieter side column — and the copy has been cut down to what the page can't already tell you at a glance.

### Fixed

- **One-time maintenance tasks are now tracked in their own ledger.** Internal bookkeeping that runs once per update was being recorded in the wrong place; it's now tracked separately so every future update applies exactly the maintenance it should — no more, no less.

## v0.89.0 — 2026-06-12

### Improved

- **A simpler sidebar.** Watch History no longer has its own sidebar entry — the Watch group is now just Home, Library, and Upcoming. The history page itself is unchanged (heatmap, stats, search, and entry removal all still there): open it via the new **View full watch history** link on the Status page's Playback panel, or go to `/history` directly.

## v0.88.9 — 2026-06-12

### New

- **Old bookkeeping cleans itself up.** Media Centaur now keeps housekeeping data — download history events, resolved incidents, finished image work, internal job records — for a sensible window and sweeps anything older once a day. Each subsystem's drill-in on the Status page gains a **Data retention** panel showing what's kept, for how long, and when the last sweep ran. Your watch history is kept forever.
- **Movie downloads show what you're confirming.** The confirm step when downloading a movie now shows the film's overview, runtime, and genres — so you know it's the right one before searching for releases.

### Improved

- **The Back button only peels layers now.** On gamepad and keyboard, Back closes modals, drawers, and sub-menus — it no longer jumps to the main navigation. Press Left at the left edge of a page to reach the sidebar; that's the one consistent way there.

### Fixed

- **Deleting a show with many episodes is more reliable.** The file-cleanup step now runs in batches instead of one oversized operation.
- **Deleting a show or movie now cleans up everything related to it** — audio/subtitle preference overrides, release-tracking links, and tracked artwork no longer linger. Replacing an image with a different file type also removes the old file.
- **Incident details no longer repeat the subsystem description.** The incident view on the Status page goes straight to the incident instead of re-showing the briefing you just read.

## v0.88.8 — 2026-06-11

### Improved

- **The episode picker starts collapsed.** When you plan a show download, seasons now show as compact rows instead of one long episode list — click a season to expand its episodes. The season checkboxes and the quick presets (Everything aired, Continue from my library, Latest season) still select without expanding, so a many-season show is no longer a wall of checkboxes.

## v0.88.7 — 2026-06-11

### New

- **Remove a release from a plan with one click.** Every release row on the plan board now has a ✕ button that takes that release out of the whole plan and re-plans without it — the way to say "no all-in-one pack, give me season packs instead."
- **Overlapping downloads are flagged before you grab.** If you swap an episode to its own release while a bigger pack still contains it, the board now warns that those episodes would download twice — with a one-click fix that removes the containing pack and re-plans, keeping your choice.

### Improved

- **The Downloads search is ready to type the moment you arrive.** The search box focuses itself when you open the page, and again when you switch between media and release search.
- **Offline messages now sound like a desktop app.** When the interface briefly loses Media Centaur (a restart, the machine waking from sleep), the message reads "Media Centaur isn't responding — resuming automatically" instead of talking about the internet or a server.

## v0.88.6 — 2026-06-11

### New

- **Download plans narrate their search.** While a plan is being worked out, the board shows a step-by-step panel: the search starts with all-in-one releases, then season packs, then individual episodes — and the panel tells you which step is running, what each step found, and when deeper steps were skipped because everything was already covered.
- **Find more alternatives on demand.** The swap picker's Options list shows what the plan's searches have already seen — which can be sparse now that searches stop early. A new **Find more** button runs that span's own searches and fills in the alternatives (recent searches are reused, so it's quick).

### Improved

- **Plan searches are far lighter on your indexers.** The planner only searches individual episodes that broader results didn't cover. A ten-season show whose season packs are available now costs a couple dozen searches instead of hundreds — and re-running a plan only re-searches as deep as it needs to.
- **The message shown while an update installs is simpler** — it no longer mentions reconnecting.

## v0.88.5 — 2026-06-11

### Fixed

- **TV shows no longer vanish from the download search.** Searching the Downloads page for a show could return only movies — results were grouped movies-first and cut off before any show appeared. Movies and shows are now ranked together by relevance, so the title you typed comes back on top. The Track New Releases search on the Upcoming page gets the same fix.

### Improved

- **The download search shows more results.** The dropdown now lists up to 20 matches in a scrollable list instead of stopping at 8.

## v0.88.4 — 2026-06-11

### Improved

- **Swapping or auto-retrying a release cleans up the old download.** When you pick an alternative release, or Media Centaur abandons a dead one (no seeders) and searches again, the replaced download is now removed from your download client instead of lingering under "Other downloads".

## v0.88.3 — 2026-06-11

### Improved

- **Cancelling a download plan now cleans up after itself.** When you cancel a pursuit, its in-flight downloads are removed from your download client too (partial data deleted; files already in your library are untouched) — no more ownerless torrents quietly downloading under "Other downloads".

## v0.88.2 — 2026-06-10

### Fixed

- **A multi-episode download plan no longer collapses when its first file arrives.** The post-download check compared every arriving file against the plan's first episode, decided the download was "wrong", and cancelled the entire pursuit — leaving the remaining torrents downloading with no owner under "Other downloads". Each arriving episode now checks off exactly its own slot, and the pursuit completes only when everything you asked for has landed.
- **Plans no longer grab the same episodes twice.** When a season pack and individual episodes were both available, the planner could pick the pack *and* several episodes it already contains — duplicate downloads and wasted disk. Season packs now win outright; a higher-quality single episode stays one click away under the release's Options instead of being added on top.

## v0.88.1 — 2026-06-10

### Improved

- **Search results now show poster artwork.** The Downloads search, the Track New Releases dialog, and the download-planning screens all display the title's poster instead of a generic icon.
- **Release search is now a single search box.** Type your query and press Enter — same as the media search; the separate Search button is gone.
- The Downloads page is back to a single column everywhere, with bookkeeping like download history collapsed at the bottom.

### Fixed

- The search boxes' magnifying-glass and command-line icons were invisible — the input field painted over them. They now show up.
- Page background artwork fades out smoothly instead of ending in a hard painted edge.

## v0.88.0 — 2026-06-10

### New

**Search for what you want to watch — Media Centaur plans the downloads.** The Downloads page now opens with one question: *What do you want to watch?*

- Type a movie or show name and pick from the results — no release-name guesswork needed.
- For shows, choose what you want: everything aired, continue from where your library ends, or just the latest season — or hand-pick seasons and episodes.
- Media Centaur searches your indexers and lays out a coverage plan — which releases cover which episodes, preferring season packs when they're the better deal — with file sizes shown throughout.
- Review the board, swap any release for an alternative (a picker shows your options; suspicious undersized releases are flagged and pushed down rather than hidden), then approve. Nothing is grabbed until you do.
- Plans are durable drafts — leave mid-review and resume later from the Downloads page.

**A season grab is now one pursuit, not a pile of rows.** Grabbing several episodes creates a single pursuit with per-episode progress — a segmented strip shows what's landed, in flight, or failed, and you can drill into any episode to swap its release or retry it.

**Release tracking and downloads now speak the same language.** When a show you're tracking drops a new episode, it flows through the same planning path as a manual search. Episodes that can't be found yet are remembered and watched — the Downloads page shows a quiet "Watching for N releases" pointer, and tracked-but-unfound episodes surface on the Upcoming page too.

**"Ask first" auto-grab mode.** A new Settings option makes tracked releases prepare a plan and wait for your approval instead of grabbing automatically.

### Improved

- **The Downloads page got a full visual overhaul.** Pursuits with known artwork render as identity banners with backdrop and logo treatment, the pursuit detail view opens with a proper hero, and every page now carries its own ambient backdrop.
- **Wide displays get a command-center layout.** On big screens the page splits into a main column for search and active pursuits and a side rail where History and other downloads are always in view — and the backdrop artifact that clipped mid-screen on 4K is gone. Smaller windows keep the familiar single column.
- When a pursuit needs a different release, you always pick from a list of options — the app never silently re-rolls the dice for you.
- Plan review is comfortable from the couch — larger type and cells in the plan view.

### Fixed

- A multi-episode pursuit now claims every torrent it started — season packs no longer show up as unrelated "other downloads".
- Releases that already failed for a pursuit are excluded when re-planning, ending retry loops on known-bad releases.
- Discarding a draft plan asks for confirmation, the same as cancelling a download.
- The pursuit detail view no longer stacks duplicate progress bars when a pursuit has several torrents.
- The home page hero no longer overlaps the content below it at certain window sizes.

## v0.87.1 — 2026-06-09

### Fixed

- The System tile on the Status page now shows memory and database sizes in sensible units (MiB, KiB) instead of rounding everything up to GiB.
- Detail rows on the System tile are easier to scan — each value now sits beside its label instead of being pushed to the far edge of the panel.

## v0.87.0 — 2026-06-09

### Improved

**The Status page tiles now show what each part of Media Centaur is doing — not just whether it's healthy.** Open Status and click any subsystem tile to drill in:

- **Playback** shows what's playing now with progress, or — when nothing's playing — what you've recently watched, plus lifetime totals: hours watched, titles completed, and your current day streak.
- **Downloads** shows whether your download client and Prowlarr indexers are reachable at a glance, plus throughput totals — how many acquisitions have succeeded, your success rate, and how many are active right now (which links straight through to the Downloads page).
- **Updates** previews **what's new** in an available release before you install it, and keeps an expandable history of the versions you've run — open any one to read the improvements it brought.
- **System** reports the app's runtime health: how long it's been running, memory and process usage, your database size, and host details (operating system, Erlang/Elixir versions).
- **Metadata** shows recent activity from The Movie Database — the last few titles enriched and any low-confidence matches waiting for review.

Throughout, colour is reserved for things that need attention, so a healthy Status page stays calm and anything that needs a look stands out.

## v0.86.1 — 2026-06-09

### Fixed

**The Watcher tile no longer risks a blank Status page during a watcher restart.**
The new last-scan/settling display now degrades gracefully if the watcher is
momentarily restarting, instead of interrupting the Status page render.

## v0.86.0 — 2026-06-09

### Improved

**The Status page now shows what your folder watcher is actually doing.** Open
Status and click the Watcher tile to see, per folder, when it last scanned and
what it found ("Last scan 2m ago · 1,432 files · 3 new"), how many files it's
currently checking before importing them ("2 files settling"), and — when a
folder is unavailable — a plain reason why, such as "drive not mounted — waiting
for it to come back" or "inotify-tools not installed — live detection off".
Previously a folder just read "unavailable" with no explanation, and there was no
way to tell a healthy idle watcher from a stuck one. Now you can answer "I added a
file — why don't I see it yet?" at a glance.

## v0.85.3 — 2026-06-09

### Improved

**Upcoming movies now report their release dates reliably.** A tracked movie now
announces when a release is scheduled — including separate theatrical and digital
dates — and a date that shifts is shown as a change rather than piling up
duplicate entries. Past releases are no longer announced as if they were still to
come.

## v0.85.2 — 2026-06-09

### Fixed

**Movies no longer show a "Season announced" note in release tracking.** A
tracked movie was being described as if it had a TV season — producing a stray
"Season announced (1 episode)" entry in its release history. Movies don't have
seasons, so those phantom entries are gone, and existing ones have been cleared.
Genuine changes — like a release date moving — are still reported as before.

## v0.85.1 — 2026-06-09

### Improved

**A quieter, more trustworthy status board.** Diagnostics no longer reports
normal, recovered situations as problems. Reports tied to an older version
clear themselves automatically after you update, so the board reflects what's
happening now instead of piling up old history. And everyday events — closing
a browser tab, a dropped connection, or your computer waking from sleep — are
recognized as normal and no longer raise false alarms.

### Fixed

**A burst of background activity no longer floods the board with errors.** When
a lot of artwork or files were processed at once, the database could be briefly
overwhelmed and surface a cluster of error reports. That work is now handled
smoothly — without the false alarms, and recovering cleanly on its own.

## v0.85.0 — 2026-06-09

### Improved

**All preferences now live in Settings.** The configuration file
(`media-centaur.toml`) holds only the essentials the app needs before it
starts: the database location, the web port, and your initial watch
folders. Everything else — your TMDB key, download client, playback
paths, and so on — is managed in the app on the **Settings** page. If you
used to hand-edit the config file for those, your existing values are
already saved in the app and any leftover entries in the file are simply
ignored. There's nothing you need to do.

## v0.84.0 — 2026-06-08

### Fixed

**Multi-season box sets are matched automatically instead of piling up in
Review.** When a show was stored as a full-series pack — a folder named
something like "Show Name (2006) Season 1-7 S01-S07" with each season in its
own subfolder — the season-range text got tangled into the show's name. The
result didn't match anything online, so every episode landed in the Review
queue. These packs are now read correctly and matched on their own.

## v0.83.3 — 2026-06-08

### Fixed

**The TMDB search box on the Review page stays open.** When matching a file to
a movie or show, starting a search used to snap the search box shut the instant
you clicked Search (or pressed Enter), so its results never had a chance to
appear. The box now stays open and shows its matches so you can pick one.

## v0.83.2 — 2026-06-08

### Improved

**Download-client connection alerts are quieter and clear themselves.** A brief
network hiccup with your download client used to raise a cluster of duplicate
alerts on the Status page that lingered even after the connection was fine. Now
a momentary blip raises nothing at all, and a genuine outage shows a single
alert that clears itself automatically once the connection recovers.

## v0.83.1 — 2026-06-08

### Fixed

**Incident lookup by ID is reliable again.** Finding a specific incident by its
ID — the value in a `/status` incident link — could silently come up empty in
the troubleshooting tools. Those IDs now resolve correctly.

## v0.83.0 — 2026-06-08

### Improved

**Share a link straight to an issue.** When you open an issue from the Status
page, the address bar now points at that exact issue. Copy the link and a
bookmark or a paste into chat reopens the same detail view — already focused on
the problem — instead of dropping you on the generic Status page. The browser's
back button closes the issue and returns you to where you were.

## v0.82.5 — 2026-06-08

### Improved

**Faster diagnosis when something goes wrong.** When you report a problem, the
recorded incident now keeps a full snapshot of what was happening at the time —
the surrounding log lines, the health of each part of the app, and the details
the affected component reported. That picture survives restarts, so an issue
can be understood after the fact even once the live log has scrolled past it.

## v0.82.4 — 2026-06-08

### New

**Click an issue on the Status page to see what's going on.** When a subsystem
flags a problem, you can now click the issue to open a detail view — what that
part of Media Centaur does, when and how often the problem happened, and the
recent log lines — so you can understand it before deciding whether to report
it. The *Report this* button now lives inside that view, so reporting follows
reading the issue rather than coming first.

### Improved

**The problem-report wizard no longer closes if you click outside it or press
Escape.** While you're writing up a report, a stray click or keypress won't
discard what you've typed — close it deliberately with the buttons in the
dialog. Quick pop-up dialogs elsewhere in the app still close the easy way.

## v0.82.3 — 2026-06-08

### Improved

**Each subsystem panel on the Status page now opens with a plain-language
summary.** When you select a subsystem in the System Health board — Watcher,
Import, Metadata, Playback, Library, Downloads, Updates, or System — the panel
now leads with a short description of what that part of Media Centaur does and
what you'd notice if it stopped working, before showing its recent activity,
any issues, and technical logs. The panel reads top-to-bottom as an explanation
rather than just a status light.

### Fixed

**A manual update check no longer installs an update on its own.** Pressing
*Check for updates* now only tells you whether a new version is available;
installing stays a deliberate, separate step. Automatic installs (when you've
opted into them) are unaffected.

## v0.82.2 — 2026-06-08

### New

**The Updates panel now keeps a history of the versions you've run.** Open
**Updates** in the Status page's System Health board and you'll see the versions
Media Centaur has updated through, each with the date it started running — so you
can tell at a glance when you last updated and what you were on before. The list
starts building from this release onward.

## v0.82.1 — 2026-06-07

### Improved

**The "Your library" overview now lives inside the Library tile on the Status
page.** Instead of sitting at the top of the page, the library summary — counts
and size, recently added, pending work, completeness gaps, and storage outlook —
now appears when you select **Library** in the System Health board, fleshing out
that subsystem's panel alongside its technical logs.

## v0.82.0 — 2026-06-07

### New

**The Status page now opens with a "Your library" overview.** Above the usual
system-health board you'll find a quick read on the library itself: how many
movies, shows, and episodes you have and how much space they take up, a strip of
your most recently added titles, and three at-a-glance cards —

- **Pending work** — how many files are waiting for review and how many downloads
  are in progress, each linking straight to where you handle them.
- **Completeness gaps** — titles missing artwork or details, and series with gaps
  in their seasons, so you can spot what's worth tidying up.
- **Storage outlook** — free space on each drive, with a warning when files on an
  offline drive are at risk of being dropped from the library.

The overview updates on its own as your library changes.

## v0.81.0 — 2026-06-07

### Improved

**Opening Settings no longer kicks off its own update check.** Media Centaur
already checks for new releases on a regular schedule in the background, so the
extra check that fired every time you opened the Settings page was redundant
network traffic. The page now just shows the latest known result instantly, and
the **Check for updates** button is still there whenever you want to look right
now.

## v0.80.3 — 2026-06-07

### Fixed

**Dismissing an issue on the Status page now removes it for good.** Previously a
dismissed issue could quietly come back — most noticeably after a restart —
because it was only marked resolved rather than deleted. Dismissing now clears
the issue and its recorded history from Media Centaur entirely. (If the same
fault genuinely happens again, it'll surface as a fresh issue, so you're never
left in the dark about a live problem.)

## v0.80.2 — 2026-06-07

### Fixed

**"Check for updates" no longer gets stuck on "Checking…".** When you checked
for updates manually — or simply opened Settings — the card could stay on
"Checking…" indefinitely even though the check had already finished. It now
always shows the result: up to date, an available update, or a clear error.

## v0.80.1 — 2026-06-07

### New

**The Status page now shows an Updates tile.** Media Centaur's self-update has
joined the Status board: a calm tile that turns amber or red only if updating
itself runs into trouble — checks repeatedly failing to reach GitHub, checks
that have stalled, or an install that failed. Drill into the tile to see your
current version, when it last checked and when the next check is due, whether
automatic install is on, and a live progress bar while an update is applying. An
available update is shown as information, never flagged as a problem.

## v0.80.0 — 2026-06-07

### Fixed

**Automatic updates now work the way the settings describe.** If you choose how
often Media Centaur checks for updates, it now honours that interval — a short
setting like 15 minutes was previously stretched to roughly once an hour. And
when *Install updates automatically* is on, a new version now downloads and
installs on its own once it's found, instead of quietly waiting for you to press
*Update now*.

### New

**A short notice marks the pages that are still being built.** The Upcoming,
History, Downloads, and Status pages now show a small "work in progress" banner,
so it's clear what's finished and what's still on the way.

## v0.79.3 — 2026-06-07

### Improved

**The Updates card now shows when the next check will happen.** Settings →
System tells you how often Media Centaur checks for updates and, roughly, when
the next check is due (for example, "every 6 hours — next check in about 2
hours"), or that automatic checks are off.

## v0.79.2 — 2026-06-07

### Improved

**Update settings now have their own place.** The "automatically check" and
"install automatically" options moved out of the System card into a dedicated
**Updates** section in Settings. The System card keeps the manual *Check for
updates* / *Update now* actions and now briefly explains how updating works.

## v0.79.1 — 2026-06-07

### Improved

**Tidied the update-frequency setting.** The "check every … minutes" field in
Settings → System → Updates now reads as a single plain sentence instead of an
all-caps label, matching the rest of the card.

## v0.79.0 — 2026-06-07

### New

**Media Centaur can now install updates on its own.** Turn on *Install updates
automatically* in Settings → System → Updates and new versions are downloaded and
installed without you lifting a finger. If something is playing when an update is
found, it waits until playback ends — your session is never interrupted by a
restart. It's off by default, so you stay in control unless you opt in.

### Improved

**You can choose how often Media Centaur checks for updates.** Settings → System →
Updates now lets you set how frequently the background check runs, or switch it off
entirely and only check when you press *Check for updates*. The card also shows
when it last checked. Checks use GitHub's public release feed, which has an hourly
limit per network, so the minimum is every 15 minutes — plenty, since new releases
are infrequent.

## v0.78.4 — 2026-06-06

### Improved

**The Status page is easier to work through.** The item you have selected is now
clearly highlighted, you can dismiss issues you have already dealt with, and you
can drill into the details of each area in a tabbed panel.

### Fixed

**The "Track New Releases" search box no longer loses focus while you type.** When
you opened the tracking dialog and clicked into the search field, it could
unexpectedly lose focus a second or two later as suggestions and results loaded —
kicking you out of the box mid-search. It now stays put so you can type and search
without interruption.

## v0.78.3 — 2026-06-05

### Improved

**A crisp new app icon that adapts to your browser theme.**
Media Centaur has a redesigned icon — a bold centaur archer that stays sharp in your browser tab, on
your home screen, and when you install Media Centaur as an app. It automatically switches between a
light and a dark version to match your system theme. The project website now uses the same icon.

## v0.78.2 — 2026-06-05

### Changed

**Reporting a problem now posts to GitHub, under your own account.**
When you report a problem, Media Centaur copies the report to your clipboard and opens a pre-filled
**GitHub issue** for you to post — so reports actually reach the developers and you can follow along as
they're worked on. Your report is still automatically scrubbed of file paths, keys, IP addresses, and
emails, and you review and edit the exact text first. One thing to know: the issue is **public**, so
give it a last glance before posting. No GitHub account? Use the **Copy** button and share the text
however you like. (Posting needs a free GitHub login.)

### Fixed

**Problem reports no longer silently fail to send.**
Reports previously tried to send in the background and could quietly fail with a "couldn't send
automatically" message. Reporting now goes through GitHub every time, so a report you take the time to
write actually gets through.

## v0.78.1 — 2026-06-05

### Fixed

**Updating no longer flashes a scary red "Not connected" error.**
While the app restarts to apply an update, you now see a calm "Applying update" notice instead of the
red connection error. The brief disconnect during an update is expected — and now it looks that way.

### Improved

**The Status board is cleaner and easier to navigate.**
The pending-review count has been removed from the board, and the subsystem card you're on now stands
out with a gold highlight when you navigate by keyboard or controller.

## v0.78.0 — 2026-06-05

### New

**You can now report a problem even when Media Centaur didn't catch it.**
The Status page has a new **Report a problem** button. Use it when something feels off but the app
hasn't flagged anything itself — Media Centaur attaches a snapshot of how the system is doing right
now, so your report still gives the developer useful context. As with every report, you review and
edit exactly what's included before it's sent, and if it can't be sent automatically you get the full
text to copy and share yourself.

**The Status icon flags problems you haven't seen yet.**
When Media Centaur detects something worth your attention, a small marker appears on the Status item
in the sidebar — so you'll notice from anywhere in the app, not only when you happen to open the
Status page. Opening the Status page clears it.

## v0.77.8 — 2026-06-05

### Fixed

**Media Centaur no longer fails to start after a background problem was recorded.**
If something went wrong in the background — for example a drive going offline — Media Centaur
quietly noted it so it could show you later. But once such a note had been saved, the app could
fail to start up at all, getting stuck in a restart loop. Startup now handles those saved notes
correctly, so the app opens normally every time.

### New

**A new Status page shows the health of each part of Media Centaur at a glance.**
The Status page now has a Subsystem Health Board: a tile for each part of the app — file watching,
the import pipeline, the movie database connection, and playback — coloured by how it's doing. Click
a tile to drill in and see recent activity and any problems for that area.

**You can now send a diagnostic report when something goes wrong, with full control over what's shared.**
When the Status page surfaces a problem, you can send a report to help get it fixed. A short,
step-by-step flow shows you exactly what will be included before anything leaves your machine, and
if sending isn't possible it falls back to copying the details so you can share them yourself.

### Improved

**The Status page is now focused on health and live activity.**
Less useful sections (recent changes, recently watched, the old error summary, and catalog counts)
were removed so the page concentrates on what's actually going on right now.

## v0.77.7 — 2026-06-01

### Fixed

**Installing an update no longer flashes a scary "not connected" error while the app restarts.**
When you install an update, Media Centaur briefly restarts itself to load the new version. During
that moment it used to show a red "Not connected to server" message — as if something had gone
wrong — even though the restart was perfectly normal. Now it shows a calm "Applying update" notice
instead, so you know the app is just finishing up and will be right back.

## v0.77.6 — 2026-05-31

### Fixed

**Movie collections no longer show up blank — they recover their artwork on their own.**
When a collection (like a film series or franchise) was first added, its poster and backdrop
occasionally failed to arrive — usually a brief hiccup talking to the movie database. The
collection then stayed blank no matter how many more films from it you added. Now, the next time
you add another film from the same collection, Media Centaur fills in the missing poster and
backdrop automatically.

### Improved

**Collections always show a poster and backdrop, even when the movie database has none for them.**
Some collections have no artwork of their own in the movie database. Rather than leave them blank,
Media Centaur now borrows a poster and backdrop from one of the films inside the collection, so
your library never has an empty-looking tile.

## v0.77.5 — 2026-05-31

### Fixed

**Pressing Enter on the Downloads page now reliably starts your search.**
If you typed a query and hit Enter quickly, the search box could lose focus without running the
search, leaving you to click the Search button instead. Enter now always searches.

## v0.77.4 — 2026-05-31

### Fixed

**Manual-search downloads now clear from your queue even when the download client drops the finished torrent.**
The previous release taught Media Centaur to recognise a download by its torrent fingerprint, but a
follow-on gap could still leave a request stuck: when a file finished and landed in your library
before Media Centaur recorded where it had downloaded to, the request stayed open showing
"Downloaded". Media Centaur now records that location as soon as the download appears, and also
recognises files whose release name includes the file type as a trailing word (for example a name
ending in "… x264-FS mkv"). Stuck requests like these now complete on their own.

**Deleting a library entry with many files no longer freezes the dialog.**
Removing an entry that tracked a large number of files could briefly lock up the confirmation
dialog while the files were cleared. That work now happens in the background, so the dialog stays
responsive.

## v0.77.3 — 2026-05-31

### Fixed

**Downloads you start from a manual search now reliably finish and clear from your queue.**
When you searched by hand and picked a release, the file could land in your library while its
download stayed stuck showing "Downloaded". This happened whenever the downloaded file's name
did not exactly match the result you picked — an added "LIMITED", "PROPER", or "REPACK" tag, a
tracker prefix, and the like. Media Centaur now identifies the download by its torrent
fingerprint rather than its name, so it recognises the file and completes the request no matter
how the name differs.

## v0.77.2 — 2026-05-30

### Fixed

**Your controller can no longer act on a Media Centaur window you can't see.**
If a Media Centaur page was left open in the background — hidden behind other
windows, on another desktop, or minimised — a connected gamepad could still
drive it, occasionally launching playback in a window you weren't even looking
at. Gamepad input is now accepted only by the Media Centaur window you actually
have in front of you.

## v0.77.1 — 2026-05-30

### New

**Moving your media to a new drive no longer empties your library.** Move your
files, then point Media Centaur at the new location in **Settings → Library →
Watch Directories**. On the next scan, files that simply moved — same folder
layout, same size — are recognised and re-linked to their existing entries, so
your watch history and details carry over instead of being re-imported as brand
new. (A file you *renamed* or re-encoded still comes in as new.)

### Improved

**There's now a "Scan now" button in Settings → Library**, right where you
manage your watch directories — so after moving or adding files you can pick
them up immediately instead of hunting through other screens.

### Fixed

**Clearing the database now fully resets.** Previously, using **Clear database**
in the Danger Zone could leave behind internal file records that made the next
scan skip your media — so the library stayed empty until you restarted the app.
A clear now rebuilds cleanly from what's on disk.

**Fixed a rare server error when a missing image was requested.** Missing
artwork now always falls back to the usual placeholder instead of erroring.

## v0.77.0 — 2026-05-29

### New

**You can now hide titles below posters for a clean wall-of-posters
view.** A new toggle under **Settings → Library → "Show titles below
posters"** suppresses the title and type/year line beneath each poster
card on the Library page. Leave it on for the default labelled grid,
turn it off when you want pure artwork.

## v0.76.0 — 2026-05-29

### Improved

**You can now drive the Library's tabs, sort, and filter with a keyboard or
gamepad.** After the Library page's recent redesign, its type tabs (All /
Movies / TV), the sort menu, and the name filter couldn't be reached without a
mouse. Press up from the poster grid to jump to the toolbar, move across it
with left/right, open the sort menu with Select (A on a gamepad), and type
straight into the filter.

### Fixed

**Returning to the Home hero no longer leaves it half cut off.** When you
navigate back up to the featured title with a keyboard or gamepad, the page now
scrolls to the top so the whole hero — including the Play and More info buttons
— is visible, instead of stopping partway with the top of the hero clipped.

## v0.75.0 — 2026-05-29

### Fixed

**Pages no longer flash empty "0" placeholders while loading.** Opening the
Library — or Home, History, Upcoming, Review, Downloads, or Settings — used to
briefly show blank counts and an empty page before your real content appeared.
Every page now renders your actual library the moment it opens.

### Improved

**The Library toolbar is cleaner and easier to scan.** The duplicate counts on
the All / Movies / TV tabs are gone (the same totals already sit in the header
just above), the selected tab has a subtler look, the sort and filter controls
now line up on a single row, and the search box stays tucked into a compact
icon until you click it.

## v0.74.1 — 2026-05-29

### Improved

**When an update is available, the release notes are visible right away.**
"What's new" now appears directly under the update instead of being tucked
behind a collapsible section, and a duplicate "View on GitHub" link was removed
for a cleaner layout.

## v0.74.0 — 2026-05-29

### Improved

**The "Recently Added" row on the home page now has a "See all" card at the
end.** Matching the "Continue Watching" row above it, you can jump straight to
your full library from the end of the row — with a keyboard, gamepad, or mouse.

## v0.73.6 — 2026-05-29

### Improved

**The keyboard and gamepad cursor holds its place across more of the app when
content refreshes in the background.** The previous release kept the Library
grid from losing your spot when new media arrived; the same protection now
extends to the home page rows and toolbars, so a background update never
bounces the highlight away from where you were.

## v0.73.5 — 2026-05-29

### Fixed

**The highlight no longer jumps away while you browse the Library and new media
arrives.** When you navigate the Library with a keyboard or gamepad and the
library refreshes in the background — for example, a finished download is added
— the cursor now stays on the item you were viewing. Previously the refresh
could drop the highlight, so your next press would snap back to the first item
or out to the sidebar menu.

## v0.73.4 — 2026-05-29

### Fixed

**A lone "Coming Up" release on the home page no longer stretches across the
whole row.** When only one upcoming release was scheduled, its artwork
ballooned to full width and looked out of place. It now keeps the same size
it would have alongside other releases, with a "See all" shortcut filling the
space beside it.

## v0.73.3 — 2026-05-28

### Fixed

**The Status page sections are now evenly spaced.** The "Errors" panel sat
flush against the cards above it instead of leaving the same gap as the
other sections. Spacing is now consistent all the way down the page.

## v0.73.2 — 2026-05-28

### Fixed

**Installing Media Centaur no longer stops you from logging in to your Linux
desktop.** On some desktops — most notably Ubuntu and other GNOME-based
systems — the background service set up during install could interfere with
the desktop session, leaving you stuck at the login screen. The service now
starts without touching desktop startup, so logging in works normally.

If you are currently locked out, switch to a text console (Ctrl+Alt+F3),
log in, and run `systemctl --user disable --now media-centaur.service` to
restore your desktop login — then update to this version, which fixes the
underlying cause.

## v0.73.1 — 2026-05-25

### Fixed

**The keyboard and controller highlight is no longer cut off on the first
title in each home page row.** When you moved the selection to the leftmost
card in Continue Watching or Recently Added, the highlight outline was
clipped along its left edge. It now draws fully around the first card.

## v0.73.0 — 2026-05-25

### New

**You can now drive the home page entirely with your keyboard or
controller.** The home page — the hero banner plus the Continue Watching,
Recently Added, and Coming Up rows — was previously the one screen you
couldn't navigate without a mouse. Now the arrow keys or d-pad move up and
down between the rows and left and right along each one, Select (Enter / A)
opens a title's details, Play (P / Start) starts playback, and Back
(Escape / B) returns you to the sidebar. When you close a title you opened
from a row, focus returns to exactly the card you came from.

### Fixed

**Keyboard and controller focus now settles correctly on the Watch
History page.** Opening Watch History could leave the cursor in an
unfocused state and skip restoring your place in the sidebar. Focus now
lands on the filter toolbar as intended.

## v0.72.18 — 2026-05-24

### Fixed

**Your gamepad no longer controls Media Centaur while you're playing
something else.** If you left Media Centaur open on one workspace (or a
second monitor) and switched away to a game, your controller could still
trigger actions in Media Centaur in the background — scrolling the
library or starting playback while you played. Media Centaur now responds
to the gamepad only while its own window has focus, so the controller
goes entirely to whatever you're actually using. Click back into the
Media Centaur window to hand the controller back to it.

## v0.72.17 — 2026-05-24

### Fixed

**The Downloads page no longer shows the same release twice.** When your
torrent tracker prefixed a download's name (for example
`www.SomeTracker.org - …`), Media Centaur couldn't tell that the torrent
belonged to one of your active pursuits — so the release appeared both
under Active pursuits (wrongly labelled "Downloaded — no file has landed
in your library") and again under "Other downloads", as if it were
unrelated. Pursuits are now matched to their torrents by the download's
infohash, which the tracker can't mangle, so a download shows up in
exactly one place with its real, live status. Existing in-progress
downloads heal themselves the next time the page refreshes — no action
needed.

**Long release names no longer push the Downloads page sideways.** Very
long torrent names in Active pursuits and History could stretch the page
wider than the window and add a horizontal scrollbar. The names now
truncate cleanly within the page.

## v0.72.16 — 2026-05-24

### Improved

**The detail view makes better use of wide screens.** When you open a
series or movie on a full-width window, its network, rating, original
language, and genres now sit alongside the play button instead of
dropping below the description — closing the empty gap that used to open
up next to the buttons. Narrower and split-screen windows are unchanged.

## v0.72.15 — 2026-05-24

### Improved

**The Downloads page no longer implies your pursuits are stalled when
only the download client is.** The "Live" badge next to Active pursuits
actually tracked the connection to your download client — not whether
your pursuits were progressing — so it could read as if nothing was
happening when pursuits were searching, awaiting your decision, or
importing perfectly fine. The page now stays quiet while everything's
healthy and shows a clear, scoped warning ("Download client lagging" /
"offline") only when the client connection is actually degraded.
In-progress downloads also note "last seen Nm ago" when their figures
have gone stale, so a frozen progress bar can't be mistaken for a live
one.

## v0.72.14 — 2026-05-24

### Fixed

**Season and complete-series packs now correctly show as landed.** When
you grabbed a multi-episode pack from a manual search — one torrent
holding a whole season or an entire series — the pursuit could stay
stuck on "Downloaded — no file has landed in your library" indefinitely,
even though every episode was already imported. Media Centaur now
recognizes a pack by its release folder, so the pursuit completes as
soon as the files land, the same way single movies and TMDB-tracked
downloads already did.

## v0.72.13 — 2026-05-24

### Fixed

**Movie cast now appears the moment you refresh credits.** After using
**Settings → Library Maintenance → Refresh movie credits**, the cast
and crew now show up in a movie's **More info** panel right away —
including the cast grid and the "Directed by / Written by" line.
Previously the refresh updated the data behind the scenes, but an open
movie view kept showing the old, cast-less version until the app
restarted. (TV series were already unaffected.)

## v0.72.12 — 2026-05-24

### Fixed

**Artwork now appears on the open detail view the moment it downloads.**
When you opened a title that had no image and used **Refresh artwork**
(or artwork simply finished downloading in the background), the detail
view kept showing the placeholder until you reloaded the page. The
placeholder now flips to the real poster/backdrop on its own, no refresh
needed.

## v0.72.11 — 2026-05-24

### Fixed

**Refreshed artwork now updates instantly.** When you use **Refresh
artwork** on a title and it downloads a new or corrected poster,
backdrop, or logo, the new image appears right away in the detail view.
Previously a *replaced* image could keep showing the old one for up to
an hour, or until you reloaded the page.

## v0.72.10 — 2026-05-24

### New

**Refresh artwork for a single title.** Open a movie or show, go to its
**Manage** view, and click **Refresh artwork** to re-fetch its poster,
backdrop, and logo from the metadata service. Use it when a title is
missing its image or downloaded the wrong one — no need to refresh the
artwork for your whole library from Settings anymore.

## v0.72.9 — 2026-05-23

### Fixed

**Download progress no longer shows impossible percentages.** On the
Downloads page, a torrent that was (for example) 23% complete could
display "2330%". Progress now reads correctly between 0 and 100%.

## v0.72.8 — 2026-05-23

### Fixed

**Movies and TV episodes that had silently gone missing now appear in
your library.** If a file was added while the movie/TV metadata service
was briefly unreachable, Media Centaur would detect the file but could
quietly fail to import it — so it never showed up in your library *or* on
the review screen. Those files are now imported correctly. A new
safeguard also stops a single TV season from being recorded twice, a
situation that could previously block an entire show's episodes from
appearing. If you were missing content, it should fill in on its own.

## v0.72.7 — 2026-05-23

### Fixed

**A movie you own from a collection now opens its own page, not the
collection's.** When a film collection (like a series of related movies)
has only one movie in your library, opening it now shows that movie's
details — with a note that it's part of the collection — instead of
opening the whole collection. Collections where you own two or more
movies still open as a collection. The library grid and the detail page
now always agree on whether something is shown as a movie or a
collection.

## v0.72.6 — 2026-05-23

### Fixed

**The diagnostic console no longer flashes hidden log lines when it first
opens.** It now applies your active filters before showing any entries, so
log lines you've filtered out (for example, hidden components or lower
severity levels) don't briefly appear and then vanish.

## v0.72.5 — 2026-05-23

### Improved

**Language settings are now their own section, and much easier to set up.**
Settings → Language gives your audio and subtitle language preferences a
dedicated home (they were previously tucked under Playback). "Languages
you understand" is now a searchable, reorderable list — add a language by
name, order it by preference, remove it with a click — instead of a
comma-separated box of codes. It saves as you edit.

## v0.72.4 — 2026-05-23

### Improved

**One-line install now works on macOS (Apple Silicon).** The
`curl … | sh` installer now detects Apple Silicon and installs the
experimental macOS build directly — no manual download. See the new
[macOS guide](https://github.com/media-centaur/media-centaur/wiki/macOS)
for what works, what's still rough, and how to report issues. macOS stays
experimental (Linux-developer-tested only); Linux is unchanged.

## v0.72.3 — 2026-05-23

### Improved

**Internal maintenance.** Repository housekeeping — completed planning
documents were pruned from the tree (their history is preserved in git).
No change to how Media Centaur behaves.

## v0.72.2 — 2026-05-23

### Changed

**The app is now called Media Centaur.** The misspelled "Centarr" is now
"Centaur" — across the app, the website (**media-centaur.net**), and the
project. How the app works is unchanged; only the name is different.

**Existing installs need a one-time manual switch.** The rename changes the
name of the release package, so an existing *Media Centarr* install can't
pick up this version through the in-app updater. To move to Media Centaur:

1. Stop the old service: `systemctl --user stop media-centarr.service`
2. Rename your data folder so the new app finds your library:
   `~/.local/share/media-centarr` → `~/.local/share/media-centaur`, and
   inside it rename `media-centarr.db` → `media-centaur.db`.
3. Install Media Centaur from **media-centaur.net** and start it.

Your library, settings, and watch history carry over. After this one-time
step, in-app updates work normally again.

## v0.72.1 — 2026-05-23

### Improved

**Internal maintenance.** Test-suite reliability work — the automated tests
now wait for results deterministically instead of on fixed timers, removing a
source of spurious failures — plus release-build housekeeping. No change to
how Media Centarr behaves day to day.

## v0.72.0 — 2026-05-22

### Improved

**Reliability hardening.** Internal safeguards and added test coverage so
the watch-progress and movie-collection display issues fixed in 0.71.2
can't quietly come back. No change to how Media Centarr behaves day to
day.

## v0.71.2 — 2026-05-22

### Fixed

**Watch progress updates live again.** When you finish (or make progress
on) an episode or movie, the detail screen now updates the progress bar
and the watched checkmark right away — you no longer have to close the
title and reopen it to see the new state.

**Movie collections no longer crash the detail screen.** Opening a movie
collection that contained a downloaded movie could crash its detail view.
It now opens normally.

**Playback tracking on files with many tracks.** Files carrying a lot of
audio or subtitle tracks could trigger internal errors that interfered
with playback tracking. These files are now handled correctly.

## v0.71.1 — 2026-05-22

### Improved

**Language names are spelled out.** A title's detail view now shows full
language names — *Japanese*, *English*, *Spanish* — instead of
three-letter codes, both on the *Remembered tracks* line and in the
Language detail.

## v0.71.0 — 2026-05-22

### Improved

**See and reset a title's remembered tracks.** When Media Centarr
remembers the audio or subtitle tracks for a show or movie — because you
changed them during playback — it now shows them on the title's **More
info** panel, on a *Remembered tracks* line (for example *"jpn audio ·
eng subtitles"*). A **Reset to default** button there forgets the
remembered choice so the title goes back to following your Settings →
Playback language preferences. The line appears the moment a choice is
captured, even while you're looking at the details.

## v0.70.0 — 2026-05-22

### New

**Language & subtitle preferences.** Set your preferred audio and
subtitle languages once in Settings → Playback, and Media Centarr applies
them automatically when you start something — choosing the matching audio
track and turning subtitles on or off to suit. You can also override the
choice for an individual show or movie when its needs differ from your
defaults.

**Manual downloads now finish on their own.** When you grab a release
from search, Media Centarr follows the file all the way into your library
and clears it from Active Pursuits once it lands — previously a manual
grab could sit there indefinitely showing "Not visible in your download
client." A download that finishes but never imports (for example, a
higher-quality copy of something you already have) now shows its real
stage — "Downloaded — not landed" or "In review" — instead of a confusing
message.

### Fixed

- Fixed a crash when opening a movie collection — clicking certain
  collection entries failed to load their details.
- Audio and subtitle tracks are now selected more reliably: language
  codes are matched consistently, including the "subtitles only when the
  audio isn't in your language" case.

## v0.69.0 — 2026-05-21

### New

Experimental macOS support. Media Centarr now ships a `darwin-arm64`
release alongside the Linux build, with a native macOS installer that
sets up autostart via launchd (the macOS analog of systemd) and the same
atomic install / upgrade flow Linux users have. The in-app
Settings → Overview → Update now path works on both platforms — once
installed, you upgrade the same way regardless of OS.

**macOS support is experimental in this release.** Try it on a
non-critical setup first, and report rough edges via the [macOS] issue
link on the docs site. We don't own a Mac, so first user reports are
how we'll discover what doesn't work yet.

### Improved

The README and docs site now carry visible status banners calling out
the in-progress UI overhaul and the experimental status of macOS
support, so you know what to expect at a glance.

## v0.68.1 — 2026-05-21

Internal maintenance release. No user-visible changes — the performance
baseline used to detect regressions has been refreshed against the
current code, and internal documentation was updated. See the git
history for details.

## v0.68.0 — 2026-05-20

### Improved

Navigation feels measurably snappier across the whole app. Several
sources of perceived latency on every page change have been
removed in a single sweep:

* The library page used to play a fade-and-slide-in animation on
  every card on every navigation. Cards now appear instantly.
* Posters and tiles in the home rows (Continue Watching, Coming
  Up, the upcoming marquee) now carry stable identities across
  renders, so the browser preserves the existing elements instead
  of tearing them down and rebuilding them on each refresh.
* The thin progress bar at the top of the page now only shows on
  genuinely slow operations. Fast navigations no longer briefly
  flash it.
* Modal panels open about 100ms faster.
* The sort-dropdown menu no longer plays a brief slide-in
  animation; it just appears when you open it.

Initial app load and reloads are also faster: hashed JavaScript
and CSS bundles are now served with a long-lived immutable cache
header, so the browser never re-checks them once they're cached.
A static default for input-method detection prevents a brief
focus-ring flicker on the very first paint.

## v0.67.4 — 2026-05-20

### Improved

Pages now switch without an artwork flash. Posters, backdrops, and
hero images used to render blank for a frame on every navigation
while the browser decoded the image off-thread — even when the
bytes were already in the local cache. In-flow artwork now fetches
eagerly and decodes synchronously, so each page paints with its
images already drawn. The hero and modal backdrops also claim
high fetch priority. Cast headshots and search-result thumbnails
remain lazy because they live behind reveals and can run into the
dozens.

## v0.67.3 — 2026-05-20

### Improved

Disabled the LiveView longpoll fallback. Previously, if the
WebSocket handshake didn't complete within 2.5 seconds, the page
would silently downgrade to HTTP long-polling — masking the real
connectivity problem and producing a degraded experience that
looked like a generally slow app. With the fallback off, transport
failures surface as a normal reconnect attempt instead of a hidden
slow path. On a healthy connection (essentially every connection)
nothing changes.

## v0.67.2 — 2026-05-20

### Improved

Posters, backdrops, and episode thumbnails now load instantly on
repeat visits. Image responses previously had no cache directives,
so the browser revalidated every artwork URL on each navigation —
adding a noticeable round-trip to every list, grid, and detail
view. The image server now returns local artwork with a one-hour
cache window plus a content fingerprint, and the home page's
version-busted URLs cache for a year. The first visit is unchanged;
every visit after is served from the local browser cache.

Patched two HTTP-server security advisories (Bandit chunked-encoding
DoS, Plug multipart-header DoS) by updating to upstream patched
releases. No user-visible behavior change beyond the fix itself.

## v0.67.1 — 2026-05-19

### Improved

Every page now paints instantly. Watch History, Acquisition, Review,
and Settings used to wait on a handful of database reads and capability
probes before the first paint — small individually, but the page was
frozen until the slowest one returned. Those reads now happen on a
supervised background task and stream into the page as they finish,
so the layout is up the moment you click. If a probe is slow (a
Prowlarr health check on a flaky network, for example) the page
appears with placeholders instead of stalling.

## v0.67.0 — 2026-05-18

### Improved

Modal opens are noticeably faster. Clicking into a title — from
anywhere in the app — used to do several database lookups to figure
out what kind of entity it was before the detail panel could render.
The detail projection now maintains a direct lookup index, so opening
a TV series, movie series, movie, or video object is a microsecond
cache hit instead of a multi-query probe.

Playback stays responsive while something is running. Every few
seconds during playback, the app broadcasts a progress update so the
modal's resume indicator and the Continue Watching row track in
real time. The broadcast used to re-load the whole entity from the
database on each tick — every episode, every image, every linked
file — and that cost was paid by every connected LiveView. The tick
now reads the same data from the in-memory projection. If you left
a video playing while browsing the library before and noticed the
UI getting sluggish, that's gone.

Opening the Files tab on a long-running show no longer freezes the
modal while the app sizes each file. File stats now run in parallel
on a supervised task; the modal paints immediately and sizes fill
in as they come back. A stale network mount can no longer stall the
whole modal — each stat now times out individually.

Clicking Play on a Continue Watching card or the Home hero responds
instantly. Previously the page paused briefly while the playback
handshake completed; now the URL updates immediately and the player
starts in the background.

The Upcoming page paints right away instead of holding the navigation
open while six release-tracking queries finished one after another.
The calendar, releases, tracked items, and grab statuses now load in
parallel and fill in as they arrive.

The Library grid also avoids a small per-refresh cost: re-sorting an
already-sorted view-projection list on every entity change. Not a
felt change on its own, but it adds up across the many small refreshes
the page receives.

## v0.66.2 — 2026-05-18

### Improved

The setup tour no longer makes you wait for TMDB to re-verify when
you reopen the wizard. Previously, if you'd already gotten TMDB
working in a prior session, Next was briefly disabled after every
restart while the app re-tested your saved key in the background.
Now the wizard trusts your saved configuration and advances; if the
re-test happens to fail, you'll see a flash and can step back to fix
it. New first-time users still need a successful test to move on
(an actually-failing test still blocks).

## v0.66.1 — 2026-05-18

### Fixed

A crash on startup if your library contained a movie collection where
some constituent movies were tracked in metadata but not yet on disk.
The Library projection layer assumed every collection child had a
file present and crashed when one didn't, taking the whole service
down with it. The projection now treats "no file yet" as a normal
state — the collection still appears, the missing children are
flagged as not-present in the detail view.

If you were on v0.66.0 and saw the service restarting in a loop,
this is the patch that unblocks it.

## v0.66.0 — 2026-05-18

### Improved

The Library page and the entity-detail modal both render from
in-memory projections instead of querying the database on every
open. You should notice snappier card grids on `/library`, faster
modal opens when you click into a title, and smoother updates when
new media gets added while you're browsing.

Continue Watching now refreshes itself when a watch drive comes
back online. Previously, if a drive disappeared and reappeared,
the row would stay in its stale state until you navigated away and
back — now it picks up the change automatically.

### Fixed

A small visual glitch where the "now playing" indicator could
appear on the wrong card immediately after starting playback (it
was matching against the wrong identifier in some paths). The
right card lights up now.

### Behind the scenes

This release ships the closure of two long-running architectural
campaigns:

- **Library Schema v2.** The internal data model has been rebuilt
  around a canonical "playable item" leaf — every supporting table
  (watched files, watch progress, subtitles, images, IDs) now keys
  to that one row. Invisible today, but it unblocks future features
  like multiple cuts of the same movie (theatrical + director's)
  and multi-part episodes as natural data shapes rather than
  workarounds. See decision record ADR-047.
- **Desktop rearchitecture.** Every read path consumed by a page in
  the UI now goes through an in-memory projection layer that
  rebuilds in the background as data changes. CI now enforces this
  with a per-page database-query budget so the pattern can't quietly
  regress.

## v0.65.1 — 2026-05-17

### Behind the scenes

Follow-up to the file-presence unification: cascading deletes are
now driven entirely by the application instead of the database. No
behaviour change for end users — the same deletion path runs in the
same order as before — but future schema work on SQLite no longer
needs to dance around foreign-key constraints. See
`decisions/architecture/2026-05-17-046-app-owned-cascading-deletes.md`.

## v0.65.0 — 2026-05-17

### Improved

File-tracking reliability. The library and the filesystem watcher
now share a single source of truth for "does this file exist on
disk." Two consequences you may notice over time:

- The class of bug where the ingest pipeline silently stalled with
  orphan rows (a file detected on disk but never matched to a
  library entry, even after a restart) is now structurally
  impossible. The previous recovery path — wiping the data directory
  — should never be needed again.
- When you delete a file from disk, the cleanup cascade through your
  library is more predictable: removing the file's presence record
  cleanly removes the linked library row in the same step, rather
  than relying on two separate tables agreeing.

### Behind the scenes

Multi-phase architectural refit (the "library-presence-unification"
campaign): file-presence tracking, TTL absence detection, and
pipeline dedup all moved from the Watcher context into the Library
context. The legacy `watcher_files` table is dropped; cascade-delete
via a foreign key enforces the entity↔presence invariant; pipeline
duplicate-event suppression now uses an in-memory ETS set rather
than a database upsert side-effect. No configuration changes.

## v0.64.1 — 2026-05-17

### Behind the scenes

Internal cleanup: prunes five no-longer-referenced exports from the
acquisition boundary, finishing the third and final phase of the
acquisition-split refactor begun in v0.62. No user-visible change.

## v0.64.0 — 2026-05-17

### Behind the scenes

Internal refit: the release-search machinery (Prowlarr client, query
building, title matching, quality bounds) moves into its own
`MediaCentarr.Search` module group, separate from the acquisition
flow that consumes it. No user-visible change in this release —
this is the structural groundwork that lets the next acquisition
features land without piling more responsibilities onto a single
sprawling context.

## v0.63.0 — 2026-05-17

### Fixed

If your library has previously gotten stuck — files on disk, watcher
running, but nothing ingesting — this upgrade unsticks it. A
migration finds files the watcher had recorded but the pipeline
never matched (typically because TMDB was misconfigured at the
time), forgets them, and lets the next scan dispatch them fresh.
Your library should populate within a few minutes of restart.

### Behind the scenes

This release lands the first two phases of a multi-release
architectural refit that moves file-presence ownership from the
watcher into the library, where it belongs. The visible behavior
above is the first user-facing benefit of the refit; subsequent
phases over the next few releases will eliminate the entire bug
class structurally.

## v0.62.3 — 2026-05-17

### New

The Library page now has a Scan button when your library is empty but
watch directories are configured. A line above it shows the live count
of files the pipeline is still ingesting, so the page reads as
"working on it" rather than "nothing here". The Setup Tour now lands
you on the Library page when you finish, so this signal is visible
from the moment your tour ends.

### Fixed

Add and Remove on the setup tour's watch-directories step now respond
on the first click. They used to need two clicks because Settings
writes were updating the database but leaving the in-memory cache
stale until an async refresh caught up; same-action reads after the
write now see the new value immediately.

## v0.62.2 — 2026-05-17

### Fixed

The setup tour no longer asks you to re-enter credentials you've
already saved. Clicking Next on a TMDB, Prowlarr, or download-client
step where the key was already configured used to refuse to advance
because the (intentionally empty) password input was required. Now an
empty submit means "no change, just continue".

Prowlarr and the download client no longer need a second Next click
after their connection test succeeds. The previous flow could verify
against a half-saved configuration and report a failure that the next
click would silently fix; verification now runs once, after all fields
are saved, and the tour advances as soon as the test passes.

## v0.62.1 — 2026-05-16

### Improved

The setup tour now verifies every integration before letting you
continue. The Next button on the TMDB, Prowlarr, and download-client
steps submits the form, tests the connection, and only advances when
the test succeeds — so a typo, an expired key, or a wrong port can't
slip through and silently break the rest of the app. Optional steps
(Prowlarr, download client, mpv, ffprobe) keep a Skip button alongside
Next so you can come back to them later. Critical steps (watch
directories and TMDB) hide Skip — you must configure them for Media
Centarr to do anything useful.

The library, dashboard, and detail pages render noticeably faster.
Library views now come from in-memory projections instead of querying
the database on every navigation.

### Fixed

Pressing Enter in the watch-directory input on the setup tour now adds
the directory. Previously you had to click the Add button twice.

Submitting the download-client password on the setup tour no longer
silently clears the field without testing — the connection is
verified, and the tour advances automatically when it succeeds.

## v0.61.7 — 2026-05-15

### Fixed

Media Centarr no longer downloads a second copy of a movie after the
first copy has already landed. When a pursuit completed, snoozed
acquisition jobs for the same movie could wake hours later and grab a
different release — leaving you with two copies of the same film. The
pursuit now closes out all related acquisition work the moment a file
lands, so duplicate downloads stop at the seam.

## v0.61.6 — 2026-05-15

### Fixed

Movie collections now show up in the library view again. Files for
movies that belong to a collection (a trilogy, anthology, or any TMDB
collection grouping) were being attached to the parent collection
instead of the individual movie, which caused both the collection and
the child movie to disappear from the grid. A one-time data fix runs
during this update to repair existing entries — after restarting, your
collections will be visible alongside your other movies.

## v0.61.5 — 2026-05-14

### Fixed

Pursuits no longer get stuck "active" after the file they were chasing
has already been added to your library. The completion path now has a
safety net — once every fifteen minutes, Media Centarr checks each
active pursuit against the library and closes it out if the matching
episode or movie is already on disk. The fast path (close the pursuit
the moment the file lands) is unchanged; this just catches the rare
cases where that notification was missed.

## v0.61.4 — 2026-05-14

### Improved

The "Coming up" row on Home no longer makes its secondary cards
taller when a release picks up a status like "Seeking" — the badge
now floats in the top-right corner of the card instead of stacking
under the title, so the row keeps a consistent height whether or not
the release has a status.

## v0.61.3 — 2026-05-14

### Fixed

Pursuits for a specific episode no longer pull in noisy results from a
too-broad "Season N" fallback search. Previously, if the
episode-specific search came up empty, Media Centarr would widen to a
"Show Season 2" query — which returned a pile of unrelated
season-tagged releases and made the detail view's query list
contradict its own header ("TV • S02E02" at the top, but a "Season 2"
query sat right below it). Episode pursuits now search only for the
specific episode. If you want a season pack to be acceptable, create a
season-level pursuit — those still search both forms as designed.

## v0.61.2 — 2026-05-14

### Fixed

Clicking a grouped pursuit row in the Active Pursuits list (e.g. a
show with multiple episodes in the same state, shown as "Sample Show
— 2 episodes — Searching") now expands the row to reveal the
individual episodes. The previous release had a wiring mismatch
between the group's expand state and the click handler, so clicks
fired but the row visually never opened. The chevron now flips and
the per-episode pursuits are listed underneath as intended.

## v0.61.1 — 2026-05-14

### Improved

Opening a pursuit's detail modal is now instant. Previously, when a
pursuit was sitting on a decision card waiting for you to pick a
release, clicking the pursuit to open the modal could take roughly
half a second to a couple of seconds — Media Centarr was asking
Prowlarr for the latest alternatives before drawing the modal, and
nothing rendered until the indexer answered. The modal now opens
immediately with the pursuit's status and timeline already filled in;
the alternatives list shows a "Searching for alternatives…" spinner
and populates as soon as Prowlarr responds. You no longer pay the
indexer's round-trip every time you peek at a pursuit.

## v0.61.0 — 2026-05-14

### Fixed

Pursuits no longer go silently dead after Media Centarr cancels a
torrent that's been sitting at zero seeders. Previously, when the
system decided a release was unsalvageable and cancelled it for you,
the pursuit could end up with no active target and just sit there —
you'd only notice by opening the pursuit and seeing it had nothing
running. The dead release now cancels AND a fresh search starts
automatically for a different release of the same episode or movie,
so pursuits keep chasing on their own until they succeed, exhaust
their attempts, or you cancel them yourself.

When a download finishes while a pursuit's decision card is open and
waiting on your pick, the pursuit now picks the landed file up
automatically instead of leaving the "pick a release" prompt hanging
until you click through it.

Picking an alternative release from a pursuit's decision card now
refreshes the pursuit modal immediately. Previously the modal sat
showing stale information after you picked, so it looked like nothing
had happened until you closed and reopened it.

Manual searches no longer add two phantom entries ("user decision
recorded", "fallback initiated") to the pursuit's timeline before
the actual pick. The timeline now shows a single, clean event for
each manual pick.

### Migration

This release applies one database migration on first launch that adds
an `awaiting_decision_at` column to the pursuits table and converts
existing "needs decision" pursuits to use it. The backfill is
idempotent and reversible, and the in-app updater handles the upgrade
— nothing for you to do.

## v0.60.2 — 2026-05-14

### Improved

The Downloads page now shows the exact Prowlarr query each pursuit is
using. Previously a pursuit could sit on "Searching Prowlarr" without
telling you what string was actually being searched — so when a search
quietly returned nothing useful, there was no way to tell whether the
problem was the query, your indexers, or the release simply not being
out there. The pursuit detail panel now lists the literal queries
under the title, repeats them next to the "Searching" status, and
shows them on the decision card so you can see what generated the
alternatives. For brace-expanded queries like `Sample Show
S01E{01,02,03}`, you see each expanded query as its own line. Future
timeline entries for "Searching Prowlarr" and "No acceptable release
found" will also name the query that was run.

## v0.60.1 — 2026-05-14

### Fixed

If your media drive is mounted slightly after Media Centarr starts —
typical on a fresh boot when the service comes up faster than the
filesystem — the library now appears as soon as the drive is online.
Previously the watcher could attach to the path before the drive was
ready and silently sit on a dead file-system watcher, leaving the
library empty and only Continue Watching and Coming Up showing stale
entries you couldn't click. The watcher now polls every couple of
seconds while it's waiting for the path to become accessible, then
re-attaches and restores the library automatically.

## v0.60.0 — 2026-05-13

### Improved

The Downloads page is faster across the board. With many active
pursuits, the list now pairs each pursuit with its live download in a
single pass instead of recomputing per render, and the pursuit detail
panel updates download progress without re-fetching the rest of the
panel on every tick. Manual search feels snappier — keystrokes no
longer pay for a second round-trip to the search session before the
preview updates.

Background acquisition work scales better. The periodic pursuit check
now does a constant number of database queries regardless of how many
pursuits are in flight (previously it scaled with the active count).
Removing a tracked show cancels all of its in-flight downloads in a
single step rather than one at a time.

## v0.59.1 — 2026-05-13

### Fixed

Release tracking for a movie now clears itself once the movie lands in
your library. Previously, an auto-acquired movie would leave its
tracking entry behind, cluttering your watchlist after its job was
already done. The tracking events log records the completion so you
can see what happened. TV series tracking is unaffected — episodic
shows keep tracking as before, since new episodes continue to release.

## v0.59.0 — 2026-05-13

### Improved

The Downloads page reads at a glance now. Active Pursuits and History
rows are dense single lines — title on the left, severity-colored
status on the right, no badge in the middle to draw the eye into empty
space.

When you have several episodes of the same show in the same state —
say seven *Sample Game May Weep* episodes all searching — they collapse into
one expandable container instead of stacking as seven near-identical
rows. Click the group to drill into the per-episode list; click an
episode to open its pursuit modal.

Pursuits now tell you **what to expect**. While a pursuit is between
attempts, the status reads *"Next attempt in 2h 15m (attempt 4)"*
instead of the timeless *"Looking for an acceptable release"*. The
countdown is minute-accurate and updates whenever the worker schedules
its next try.

## v0.58.0 — 2026-05-12

### Improved

Pursuit detail now opens as a **modal over the Downloads page** instead
of a separate page. Back closes it, refresh keeps it open, and the URL
is shareable. You can scan the Downloads page and dip into individual
pursuits without losing your place.

The **Decision needed** experience reads cleanly now. When a pursuit
is waiting on you, the modal shows a single card with the alternatives,
*Search Prowlarr again*, and *Cancel pursuit* sitting together in one
action row. Gone are the duplicate prompts and the floating Cancel
button.

The Downloads page **Activity** zone is now a proper **History** zone:
one row per pursuit (no more seven copies of *Sample Game May Weep* stacked
without season/episode), filtered by terminal state (**Failed**,
**Cancelled**, **Succeeded**, **All**). The default view shows Failed
— the bucket that actually wants your attention. Live pursuits live in
the *Active pursuits* zone above; History is unambiguously past-tense.

Picking an alternative release is **instant** now — no second round-
trip to Prowlarr to look the release up after you clicked it.

Modals adapt to viewport size more gracefully — always at least 100px
of breathing room from each edge, with the description column narrower
so other metadata can spread. Hero titles get a subtle drop shadow so
they stay legible over bright backdrops.

### Fixed

Clicking an alternative release on a pursuit started via brace-expanded
search (like `Sample Show S01E{01,02}`) no longer toasts *That release
is no longer available* — it actually submits the release.

Clicking **Search Prowlarr again** no longer freezes the Downloads page
or drops you into long-poll fallback when the indexer takes a few
seconds. The search runs in the background and the page stays live.

## v0.57.0 — 2026-05-12

### Improved

Pursuit cards on the Downloads page are no longer a wall of identical
rows. A TV pursuit now shows its episode in the title — *Sample Show Fifteen
S02E01*, *Sample Show Fifteen S02E02*, and so on — so you can scan a season at a
glance.

Each card now shows a single, severity-colored status sentence that
tells you what's actually happening — *Searching — Looking for an
acceptable release*, *Decision needed — pick a release below*, or the
live torrent state when a download is matched. The attempts/origin
metadata and the recent-events list are gone from the card; both
still live on the pursuit detail page.

The entire card is the link to that detail page now — no more
*Open full →* corner link.

## v0.56.1 — 2026-05-11

### Fixed

Opening a pursuit waiting for your decision (state: **Decision
needed**) no longer hammers Prowlarr in a loop and stop responding.
Alternatives are now fetched once when the decision card appears,
not on every queue tick.

Pursuits started from the manual-search box now load their
alternatives using the query you typed, not the messy release title of
your first pick — so the "Pick a different release" list is actually
populated.

## v0.56.0 — 2026-05-11

### New

You can now **change target** on any pursuit — whether it was started
automatically or by a manual search. The previous "Re-search" button is
gone; in its place, every pursuit (auto or manual) carries its search
recipe so it can abandon the current release attempt and look for a
different one without losing history. Manual picks that get stuck no
longer dead-end the way they did in v0.55.

### Improved

The Downloads page uses clearer status vocabulary throughout: targets
move through **Seeking → Acquired → Succeeded**, with **Failed** and
**Cancelled** as the terminal failure states. The old mix of
"grabbed", "abandoned", "snoozed" is retired.

The decision card ("Pick a different release") and the manual search
form now share one code path, so a release you pick from either
surface lands in your pursuit identically — including its history,
attempt count, and ability to change target again later.

### Fixed

A pursuit that "succeeded" but never had a matching file in the
download client now shows a clear *Waiting — not visible in your
download client* hint with **Change target** and **Cancel** actions,
instead of looking stuck.

## v0.55.1 — 2026-05-11

### Fixed

Clicking **Re-search** on a stuck **manual** pursuit (one you created
from the Downloads search box, not an auto-acquisition) silently
crash-looped the background search worker. It looked like the pursuit
was searching, but no progress was ever made — the worker raised the
same error on every retry until it gave up.

The **Re-search** button is no longer offered for manual pursuits.
Instead, you'll see **Pick a different release**, which opens fresh
Prowlarr results in the decision card so you can choose a new release
directly. If something else manages to trigger Re-search on a manual
pursuit anyway, you'll now see a clear inline message pointing you at
**Pick a different release** rather than a silent retry loop.

## v0.55.0 — 2026-05-11

### Improved

Downloads and pursuits are now visually connected on the **Downloads**
page. Previously, the page showed three separate stacked lists — an
"Active queue" of torrents at the top, a list of active pursuits in
the middle, and the activity table at the bottom. You had to mentally
pair which torrent was for which pursuit.

Now each pursuit card grows a footer showing its matched live torrent
(state, progress, ETA, download client) with the cancel button right
there. Pursuits with no matching torrent show a status hint instead —
*Searching*, *Snoozed*, *Waiting — not visible in your download
client*, or *Stopped* — so you can see at a glance what's happening
without opening the detail page.

A small **Other downloads** section appears below the activity table
if you have torrents in your download client that don't pair with any
tracked pursuit (sideloaded manually, or a title-match miss).

## v0.54.0 — 2026-05-11

### Fixed

If a download appeared stuck in the **Waiting / Not visible in your
download client** state — the file was sent to the download client but
never showed up in its queue — clicking **Re-search** on the pursuit
detail page would refuse with *"This pursuit can't be re-searched right
now."* The only recovery was to cancel the whole pursuit and start
over.

Re-search now works for this state. The stuck grab is reset and a
fresh search begins immediately, just like for snoozed, abandoned, or
cancelled grabs.

## v0.53.1 — 2026-05-11

### Fixed

The **Downloads** section in the sidebar would disappear after every
update, and the only way to bring it back was to visit Settings →
Acquisition, click *Test* on the download client, save the
auto-acquisition defaults, and refresh the browser. The Downloads
nav now appears reliably as soon as both Prowlarr and the download
client are configured and their connection tests pass — no manual
test, no reload.

### Improved

The Downloads nav now appears and disappears **in real time** when
the underlying connection state changes. If you save Prowlarr or
download-client settings and run *Test*, the sidebar updates the
moment the test result comes back. Previously, the nav only refreshed
on the next page load or user interaction.

**Behavior change.** The Downloads section is now visible only when
**both** Prowlarr **and** your download client are configured and
have a passing test result. Earlier releases gated only on Prowlarr,
which meant the section could appear with no download client wired
up — a state in which the queue page had nothing to show. If you
had Prowlarr but no download client and were relying on this, open
Settings → Acquisition and finish wiring your download client; the
Downloads section will reappear automatically.

## v0.53.0 — 2026-05-11

### New

The pursuit detail page (`/download/:id`) has been redesigned around
what's actually happening to a pursuit right now, instead of the
static counters that used to sit there. The page now leads with a
live status card — "Downloading", "Snoozed", "Stalled", "Queued",
"Verifying", "Waiting" — plus a one-line description of what's
expected to happen next automatically. When the download client is
reporting progress, a progress bar shows up.

You can now act on a stuck pursuit without cancelling it. New buttons
appear on the activity card when they make sense:

- **Re-search** — for snoozed, stalled, abandoned, or
  cancelled-grab pursuits, this kicks off a fresh Prowlarr search
  right now. Snoozed pursuits keep their attempt count;
  abandoned/cancelled grabs are re-armed from a clean slate.
- **Pick a different release** — switches the pursuit into
  decision mode so you can browse alternatives in the existing
  picker.
- **Cancel pursuit** — unchanged in behaviour, but now lives in
  the activity card next to the other actions.

Pursuits that haven't seen activity in over 24 hours now surface a
"Last activity: 2d ago" footnote in red, so silently-stuck pursuits
stop looking healthy.

### Improved

The pursuit detail header is now identity-only — title, type
(Movie / TV with season and episode), year, and quality criteria.
The noisy `Attempts`, `Tried releases`, `Started`, and `Origin`
counters moved into the live activity card, where they only show
up when relevant. The bottom of the page is now labelled "History"
to make clear that it's the past, while the activity card is the
present.

## v0.52.1 — 2026-05-11

### Fixed

Republishes v0.52.0 after a release-build regression. No user-visible
behaviour changes versus v0.52.0 — the display-environment resilience
and mpv log-file capture from that release ship intact. The v0.52.0
tag never produced a downloadable build.

## v0.52.0 — 2026-05-11

### Fixed

Playback no longer fails silently with “mpv exited (status 1) before
playback started” when Media Centarr was started before your desktop
session was ready. The app now finds your Wayland or X11 session
automatically and hands it to mpv, so the player can open its window
even when the service was launched at boot. If no desktop session is
reachable at all, the flash message now tells you to sign in or
restart Media Centarr after login instead of giving you a cryptic
exit code.

The shipped systemd unit also waits for `graphical-session.target` and
imports the relevant environment variables before launch, so fresh
installs get this behaviour out of the box. Existing installs benefit
the moment they update.

### Improved

When mpv does fail to start, the cause now appears in the journal and
Console drawer — mpv's own log is captured to a per-session file and
the exit classifier summarises it. Previously, `--no-terminal` meant
mpv's error message never reached the backend, leaving only a generic
line about a silent exit.

## v0.51.3 — 2026-05-09

### Fixed

Freshly grabbed downloads briefly showed a long string of letters and
numbers as their title — qBittorrent's placeholder before it has
fetched the torrent's real name. The Downloads page now says
“Fetching torrent details…” in that window instead, then swaps in
the actual title once it's available.

## v0.51.2 — 2026-05-09

### Fixed

Cancelling a download from the Downloads page now removes the row you
clicked. The previous version sometimes appeared to delete the wrong
row visually — the actual cancellation was correct, but the UI showed
a different row disappearing until the page was reloaded.

### Improved

The app stays more responsive while it scans your library for changes.
Background work that updates pursuit health, refreshes images, and
reconciles file presence no longer holds up the live UI, and disk
health checks run in parallel so the upcoming-shows screen feels
snappier on libraries with many entries.

## v0.51.1 — 2026-05-09

Internal quality follow-ups on the v0.51.0 data-migrations mechanism —
regression tests for the runner, tightened authoring rules, no
user-visible behavior change.

## v0.51.0 — 2026-05-09

### Fixed

Active downloads that started before the pursuit feature shipped now
show up correctly on the Downloads page after this update. Previously,
an in-flight grab created on an older version could remain invisible to
the pursuit-tracking UI — its timeline, alternative-release decisions,
and detail page were all gated on a pursuit row that didn't exist. This
release backfills a pursuit for every still-active grab during the
update, so the Downloads page sees them all the moment the app
restarts. Closed-out grabs (already grabbed, abandoned, or cancelled)
are intentionally left alone.

## v0.50.0 — 2026-05-08

### New

The Downloads page now shows a freshness pill next to the active-queue
header. Green "Live" with a quiet pulse means the queue you're seeing
is current. Amber "Updated Ns ago" means the data is starting to lag.
Red "Offline" / "Auth failed" with a Reconfigure link tells you the
connection broke — no more guessing why the numbers stopped moving.

### Improved

The Downloads page feels as live as qBittorrent's own web UI. Under
the hood, Media Centarr now talks to qBittorrent through its native
incremental sync API instead of refetching the full torrent list
every poll, matching the cadence the qBittorrent web UI uses (1.5 s
when you're watching the page).

### Fixed

When qBittorrent's stored credentials stop working — typically after
the user changes the qBittorrent password without updating Media
Centarr's settings — the system no longer hammers qBittorrent once
per 1.5 s with bad credentials. It backs off to one attempt every 30
seconds and surfaces the auth failure right on the Downloads page,
instead of silently leaving you with a stale-looking queue.

## v0.49.1 — 2026-05-08

### Fixed

Aired episodes now reach your downloads page on time. Previously, the
system could go more than a day without checking for episodes that had
just aired — every restart of the app reset its 24-hour timer, so a
recent update could push the next check almost a full day into the
future. The release-tracking system now sweeps every 15 minutes for
episodes whose air date has just passed, while the heavier metadata
refresh runs every 6 hours instead of 24. The schedule survives
restarts: when the app comes back up, it picks up where it left off
rather than starting the timer over.

The Downloads page no longer feels stale on first open. New
subscribers (you opening `/download`, the upcoming zone in the
Library) now receive the current queue immediately on connect,
instead of waiting up to 5 seconds for the next poll tick.

## v0.49.0 — 2026-05-08

### New

The TV series detail panel now shows upcoming episodes inline with
the season list. Open any tracked show and you'll see scheduled
episodes interleaved among the ones you already have on disk — each
upcoming row carries the air date, formatted as "in 7d" for the near
future, "aired 3d ago" for episodes that aired but haven't landed in
your library yet, or the bare month/day for further-out releases.

When TMDB knows about a future season that doesn't have any local
files yet, that whole season appears as its own collapsible block at
the bottom of the list, so you can see what's coming next even
before the first file arrives. Untracked shows render exactly as
before — no extra rows, no empty headers.

The upcoming rows are deliberately quiet: muted, no thumbnail, no
watched toggle. They're informational, not actionable.

## v0.48.0 — 2026-05-08

### Fixed

When you pick an alternative release on a stalled pursuit, the next
search now correctly skips releases you've already tried. Previously
the system could return to the same release the user had just
rejected, since the user's pick was recorded on the pursuit but never
reached the search worker. The pursuit aggregate is now the single
source of truth for tried releases, and the search worker reads from
it directly.

## v0.47.1 — 2026-05-08

### Improved

The pursuit timeline now tells the full story of a download. Earlier
versions showed the start ("Release picked") and the eventual outcome
("Stall confirmed", "Pursuit satisfied") but nothing in between. With
this release, every state change observed by the watcher — the torrent
arriving in the queue, transitioning from queued to downloading, going
slow, stalling out, recovering, completing — is recorded as its own
entry on the pursuit's timeline.

The practical effect: when a download is sitting at "grabbed" and you
open its detail page, you now see the actual status. A torrent stuck
fetching metadata reads as "Download started — queued" instead of
silence. A download that briefly stalled and recovered reads its
ups and downs in order. The timeline stays clean — heartbeat ticks
where nothing changed are not recorded, only real transitions.

## v0.47.0 — 2026-05-08

### New

Pursuits now react to download trouble on their own. When a
torrent stalls for a sustained window, the pursuit moves to
**needs your input** so you can pick an alternative release
without having to babysit the queue. When a torrent goes a
long stretch with no peers — the strongest "this release is
dead" signal we have — Media Centarr cancels it automatically
and the pursuit stays open for fallback.

Files that arrive on disk are now matched back to the pursuit
that asked for them. If the filename matches the release that
was grabbed, the pursuit closes successfully. If a misnamed
torrent slips through and the filename is wrong for what was
expected, the pursuit cancels itself with an identity mismatch
note, and the file is left in place for you to handle through
the existing review surface.

### Improved

Stall and zero-seeder detection windows are now configurable.
The defaults (a long stall window before asking you, a shorter
one before auto-cancelling clearly dead torrents) match what
felt right in testing, but the underlying values are
settings-backed so they can be tuned without a release.

## v0.46.0 — 2026-05-08

### New

Downloads now track each acquisition goal as a **pursuit** —
a single thread that follows the goal from search through
arrival, surviving cancellations and retries. The Downloads
page shows an **Active pursuits** section above the existing
activity list, and clicking **Open full →** on any pursuit
opens a detail page with the complete event timeline:
every search, release pick, decision, and outcome appears
as a labelled entry you can scan top to bottom.

A new detail page at `/download/<pursuit-id>` shows the full
state of one pursuit — origin, attempt count, criteria,
tried-releases count, and a vertical timeline of everything
that's happened. From this page you can cancel the pursuit
at any time.

### Improved

Cancelling a download and trying again no longer leaves two
unrelated rows in the activity list — the new pursuit is
recorded alongside the original attempts under one timeline,
so you can see the full history of what was tried in one
place.

Pursuits give up gracefully. After enough failed attempts
over enough time, a pursuit marks itself **exhausted** and
stops retrying — dead releases no longer churn in the
background forever.

## v0.45.3 — 2026-05-07

### Fixed

Updated the Bandit web server to 1.11.0 to pick up upstream
fixes for three memory-exhaustion vulnerabilities reachable
via crafted WebSocket / HTTP/2 traffic. No exploit was observed
against Media Centarr — the upgrade is precautionary.

## v0.45.2 — 2026-05-07

### Fixed

The Setup Tour pages now fill the full window. Previously, on
short pages like the Welcome step, the dark gradient backdrop
stopped partway down and revealed a flat strip below.

Setup Tour forms look right at a glance. The **Re-check** and
**Test connection** buttons used to render as bare text — now
they have a visible outline so they read as buttons. The text
inputs also size correctly next to their buttons, instead of
sitting noticeably taller and forcing the buttons to stretch.

## v0.45.1 — 2026-05-07

### Improved

Setup Tour forms are easier to read at a glance. The submit
button now reads **Save** when a field is empty and **Update**
when you're changing an existing value — no more wondering
whether your previous TMDB key is still in there. Every
**Test connection** button now sits inline with its Save button
instead of dangling on its own line below the form.

The TMDB step links you straight to themoviedb.org for signup
and to the API settings page for your token, and makes it
clear that TMDB API access is **free**. The mpv step's
**Re-check** button moves inline with Save so the layout stops
breaking awkwardly. The ffprobe step now spells out that
sidecar subtitle files (e.g. `movie.en.srt`) work without
ffprobe — only embedded tracks need it. The download client
step now shows a proper select box with qBittorrent as the
single supported option, instead of a confusing free-text
field.

## v0.45.0 — 2026-05-06

### Improved

The Setup Tour you saw in v0.44.0 is now a full eight-step
walkthrough. It opens with a Welcome page that introduces the
process and outlines what you're about to configure. Every step
in the middle now carries three short blocks: **What this is**
(what the dependency does), **Why it matters** (what breaks
without it), and **What you'll need** (a concrete bullet list of
prerequisites — install commands, URLs, credentials).

A prominent color-coded callout above each form makes the current
state impossible to miss — green "This step is configured", amber
"Partially configured", red "This step needs attention", or grey
"Not yet configured". The compact pill in the header stays for
at-a-glance scanning.

The tour now ends with a **Summary** screen listing every
component with a status glyph (✓ / ! / ✗ / —), a *Required* badge
on the components the app can't function without, and an Edit
link that jumps you straight back to any step that needs more
work. Required-step counts in the headline copy adapt to your
actual progress.

### Fixed

If you finished or skipped the Setup Tour with critical pieces
still broken (no TMDB key, no watch directories), Settings →
Overview now shows a dismissible red banner so the situation
doesn't quietly persist.

## v0.44.0 — 2026-05-06

### New

Media Centarr now opens with a guided **Setup Tour** the first time
you launch after upgrading. It walks you through configuring
everything the app needs — your watch directories, TMDB API key,
mpv, ffprobe, Prowlarr, and your download client. Each step shows
what's currently configured, auto-detects binaries on common
Linux/macOS paths (`/usr/bin`, `/usr/local/bin`, `/opt/homebrew/bin`,
`/snap/bin`, `~/.local/bin`), and lets you skip any step you'd
rather come back to later.

Once you finish or skip the tour, it stays out of the way — but you
can re-run it anytime from **Settings → Overview → Run setup tour**.

The tour also surfaces a previously-hidden setting: **the path to
your `ffprobe` binary**. Earlier releases shelled out to bare
`ffprobe` from `$PATH`; if it wasn't there, embedded-subtitle
detection silently fell back to sidecar-only without telling you
why. You can now point Media Centarr explicitly at
`/usr/local/bin/ffprobe` (or wherever yours lives) — from the tour
or under **Settings → Playback**.

## v0.43.0 — 2026-05-06

### New

The movie detail panel now shows what subtitles are actually available
on the file, so you can decide whether to play it without launching mpv
first. Two sources are detected:

- **Embedded tracks** in the video container (MKV/MP4) — read from the
  file's stream metadata via `ffprobe`. Each track's language is shown
  as its ISO code (`en`, `es`, `fr`, …).
- **Sidecar files** in the same directory — `Movie.en.srt`,
  `Movie.spa.srt`, etc. Languages are inferred from the filename
  suffix; sidecars without a recognisable language code surface as
  `external` so you know they're there but not what they are.

If `ffprobe` isn't installed, the feature gracefully degrades to
sidecar-only detection — nothing crashes, nothing complains beyond a
single boot-time log line.

A new **Refresh movie subtitles** button in Settings → Library
backfills tracks for movies imported before this release. Safe to
re-run; it skips files that already have detected tracks.

TV series are out of scope for this release — per-episode aggregation
needs a different display story and will land separately.

## v0.42.2 — 2026-05-05

### Fixed

Modal dialogs (the update-progress modal, service-action confirmations,
the watch-history delete prompt, the upcoming "track new show" picker,
and others) no longer leave a thin un-dimmed strip at the bottom of the
page. The backdrop now covers the full viewport.

Canceling a download from the Downloads page no longer appears to
remove a different download from the list. The queue now matches each
row by identity instead of position, so cancellations update the
correct entry without needing a page reload.

### Improved

The cast filter on a TV show's **More info** panel is narrower and now
clearly reads as a search input — it has a leading magnifying-glass
icon and a subtle field background, instead of spanning the full panel
width.

## v0.42.1 — 2026-05-05

### Improved

The TV credits panel no longer falls over on long-running shows. Series
like *Sample Title Ef* return hundreds of cast members from TMDB across
their full run, which made the **More info** panel scroll forever. The
grid is now capped at 24 cards (the show's regulars + main recurring
cast, by TMDB billing order) and surfaces an inline filter input above
the grid whenever the underlying cast exceeds that count. Type to
filter the visible 24 in real time — the visible count stays capped
even as you narrow, so the panel never blooms.

Cast under 24 entries (movies, short-run series) is unchanged — no
filter input, all entries visible.

## v0.42.0 — 2026-05-05

### New

TV series detail panels now have a **More info** button between Play
and Manage that opens a credits view, mirroring the one movies got in
v0.40.0. The series credits view shows **Created by** at the top
(creators pulled from TMDB), an aggregate cast grid covering the
whole show (not per-season), and a meta block with network, first
aired, status, country and language. Names link to TMDB person pages,
and the panel ends with external links to TMDB and IMDb when known.

### Improved

Settings → Library Maintenance has a new **Refresh series credits**
button next to the existing Refresh movie credits one. One click
backfills creators, aggregate cast, and IMDb ids for any TV series
imported before those fields existed. Safe to re-run; series that
already have credits are skipped.

## v0.41.0 — 2026-05-05

### Fixed

Your library is now safe when a drive stays unmounted. Previously, if
a watched drive was offline for more than 30 days, the cleanup pass
would treat every file on it as "missing too long" and silently delete
the corresponding entries — including entire shows and movies whose
files all lived on that drive. The cleanup now refuses to remove
anything until the drive is back online and confirmed visible. When a
drive does come back, every absent file gets a fresh 30-day grace
window starting from the moment the drive reappears, giving you time
to verify state on a now-visible disk.

The Status page's storage section now surfaces drives that are
offline with files at risk: file count, drive name, and projected
purge date. If a drive disappears unexpectedly, you see it before the
clock runs out.

### Improved

Hero artwork and continue-watching thumbnails on the Home page now
repopulate as soon as a drive comes back online. Previously only the
small "Recently Added" posters refreshed after a remount; the larger
hero and continue-watching tiles kept showing stale placeholder art
until the page was reloaded by hand.

## v0.40.2 — 2026-05-04

### Improved

Buttons across the app now read clearly. The soft-tinted variants
(secondary blue, action green, info cyan, risky amber, danger red)
previously used a same-colour label on a same-colour tinted
background, which made them hard to read. Labels now use the theme's
default foreground colour so the tint still signals intent without
sacrificing legibility.

## v0.40.1 — 2026-05-04

### Fixed

The new **More info** button on movie detail panels did nothing when
clicked. The credits view never opened because the modal URL was
silently dropping the new view state. Now it works as intended.

## v0.40.0 — 2026-05-04

### New

Movie detail panels now have a **More info** button between Play and
Manage that opens a credits view with the director, writers, and full
cast laid out as a grid (no more horizontal scroll). Names link to
their TMDB person pages where available, and the panel ends with
external links to TMDB and IMDb (when known).

### Improved

The Settings → Danger Zone refresh button is now **Refresh movie
credits** — one click backfills cast, crew (director, writers,
composer, etc.), and IMDb ids together for any movies imported before
those fields existed. Safe to re-run; movies that already have
credits are skipped.

## v0.39.1 — 2026-05-04

### Improved

Finished the v0.39.0 TMDB-id migration: the redundant rows in the
internal external-id table that had been left behind for safety
during the transition are now removed automatically when you
upgrade. No user action required.

## v0.39.0 — 2026-05-04

### Fixed

The cast strip on a standalone movie's detail panel was always
empty, even after running **Refresh movie cast**. The internal
cause was that standalone movies didn't carry their TMDB id on the
movie record itself — so the backfill job had nothing to look up.
Existing libraries are migrated automatically: every movie, TV
series, movie series, and video object now records its TMDB id
directly. Re-run **Settings → Danger Zone → Refresh movie cast**
to populate cast for any standalone movie that's still empty.

## v0.38.1 — 2026-05-04

### Fixed

The cast strip introduced in v0.38.0 didn't actually appear on movie
detail pages. The cast data was correctly fetched from TMDB and
stored in the database, but a normalisation step in the library
loader silently dropped the field on the way to the UI. Cast now
shows up as intended after running **Refresh movie cast** in
Settings.

## v0.38.0 — 2026-05-04

### New

The movie detail panel now shows a **Cast** strip at the bottom — a
horizontally scrollable row of poster-style cards, one per actor.
Each card carries the actor's photo, their name, and the character
they played. Click any card to open the actor's TMDB page in a new
tab. Cast members without a profile photo on TMDB get a silhouette
icon so the layout stays steady.

### Improved

Settings → Library Maintenance now has a **Refresh movie cast**
button. Use it once to backfill cast data for movies that were
imported before this release; new movies pick up cast automatically
on import. The action is safe to re-run — it skips movies that
already have cast.

## v0.37.5 — 2026-05-04

### Improved

The Manage view's delete confirmations are now *inline* — no more
modal-on-modal. Click the prominent danger button once and it flips
to "Click again to confirm — Delete all files (size)" with a Cancel
link beside it; click it again to commit. Per-folder and per-file
delete buttons follow the same pattern (text changes to "Click again
to confirm" / "Click to confirm", with the file row picking up a
tinted background to mark which row is armed). This matches how
Rematch already worked in the same view, and removes the secondary
overlay that was making the modal feel cluttered. Switching to a
different delete button re-targets the pending confirmation; only
one is armed at a time.

## v0.37.4 — 2026-05-04

### Improved

The Manage view now leads with a prominent "Delete all files" danger
button (or "Delete this file" when there's only one) showing the total
size up front, so wiping a title from disk no longer requires hunting
for a hidden affordance. Per-folder and per-file delete buttons are
also always visible now instead of appearing only on hover — useful
for movie collections that sit loose at the root, and for trimming a
single stray file out of a TV series folder. The single watch root
itself never gets a delete button (deleting the watch dir would be
catastrophic), but everything inside it does.

## v0.37.3 — 2026-05-04

### Improved

The "More info" toggle inside the detail modal is now called "Manage"
with a cog icon — because the entry's main view already shows the
synopsis, genres, director, rating, and runtime, the secondary view is
really for managing what's behind it: files, identifiers, and
rematching. Inside, the redundant Metadata block (which just repeated
the hero row) is gone. External IDs collapse to one tight row per
source instead of duplicating the TMDB url and id on separate lines,
with the entity UUID demoted to a quiet footer chip — still copyable
for support, no longer competing with real metadata.

Each media file in the Manage view now also shows the technical badges
parsed from its filename — 4K, HDR, WEB, H265 and so on — plus an
"added on" date so you can see at a glance what kind of release each
file is and when it landed in your library. HDR rides a blue chip; the
rest are quiet ghost badges so the row stays scannable.

## v0.37.2 — 2026-05-04

### Improved

When the metadata sidebar of the detail panel has an odd number of
facets, the trailing one (typically Genres) now spans both columns
instead of squeezing into a single column with dead space beside it.
For movies showing only Director, Rating, and Genres, that means
Genres lays out on a single line where it used to wrap.

## v0.37.1 — 2026-05-04

### Improved

The detail panel reads more naturally now. Rating sits next to Director
on the metadata sidebar instead of dropping to its own row, so the
two most-asked-for fields share a line and the eye doesn't have to
zig-zag. The full file path no longer takes up space on the main
detail view either — it lived inside a labelled box that competed for
attention with synopsis and metadata. File details (paths, sizes,
delete affordances) are still one click away in the "More info" view,
which is where the rest of the per-file controls already live.

## v0.37.0 — 2026-05-04

### Fixed

Cancelling a download on the Downloads page now actually removes the
row and keeps it gone. Previously the row would vanish for a moment and
then reappear when the download client's next status snapshot arrived —
because the cancellation hadn't fully propagated client-side yet, so the
snapshot still listed the torrent. The page now remembers your in-flight
cancels and filters those rows out of incoming snapshots for a short
grace window, while also asking the queue monitor to refresh
immediately. If the cancel actually fails, the row reappears after the
grace window so you can see something went wrong instead of staring at
a silent empty list.

## v0.36.1 — 2026-05-03

### Fixed

Auto-grab now verifies that each search result actually matches the
show or movie you're tracking. Previously, tracking an item with a
short or common name (e.g. "Sample Show Fifteen") could trigger downloads of
unrelated releases — other shows whose name contained the word, or
even episodes of completely different shows whose episode title
happened to be "Sample Show Fifteen". The system trusted the indexer's relevance
ranking and accepted any acceptable-quality result; now it rejects
results that don't parse to the requested title and season/episode (or
movie + year) and keeps searching for a real match.

## v0.36.0 — 2026-05-03

### New

The Downloads page now flags downloads that are stuck or making little
progress, even when your download client still thinks they're
downloading. A torrent that's been crawling along at a few KB/s for an
hour, or hasn't moved at all in 10 minutes, gets a clear secondary
label below the title — "Less than 100 MB in past hour", "No progress
in 10 minutes", "Fetching metadata for over 5 min — magnet may be
dead", or "Queued for over 30 minutes". Stuck downloads also bubble to
the top of the list so they're immediately visible.

Upcoming cards across the rest of the app pick up the same signal
quietly: a download that's stuck shows its arrow icon in warning
yellow with a "Stuck" tooltip instead of the usual blue, so you can
spot a problem without having to open the Downloads page.

## v0.35.0 — 2026-05-03

### Improved

The detail panel — the modal that opens when you click a card — now
reflows on wide displays. On 4K and other high-resolution monitors,
the synopsis sits on the left at a comfortable reading width, while
director, genres, rating, network, and similar metadata stack into a
compact 2-column grid on the right instead of running edge to edge in
a long, hard-to-track line. On standard-width displays the layout is
unchanged.

## v0.34.1 — 2026-05-03

### Improved

The home page hero now rotates every 7 hours instead of once a day, so
the featured title at the top of Home changes more often. The 7-hour
interval is chosen so that even if you only open the app at a
consistent time each evening, you'll still cycle through your full pool
of eligible heroes over a few days rather than landing on the same one
repeatedly.

## v0.34.0 — 2026-05-03

### New

Settings → Services has a new **Auto-grab** toggle, alongside the
existing Watchers, Pipeline, and Image Pipeline switches. When off,
the system stops searching for tracked episodes as they air, and any
snoozed searches pause until you turn it back on. Manual grabs from
the Downloads search box keep working regardless. Useful if you run a
second instance for testing or want to take auto-grab quiet without
clearing your tracked items. Defaults to on.

## v0.33.1 — 2026-05-03

### Fixed

TV episodes auto-armed from the Upcoming tracker sometimes sat in the
Downloads list forever, showing "Attempts: 0" and "Last attempt: never"
even when the system was busy retrying behind the scenes. Searches for
those episodes now run as expected. Existing stuck rows heal
automatically the first time you launch this version — affected
downloads will start showing real attempt activity within minutes.

## v0.33.0 — 2026-05-03

Version-marker release. No code or user-visible changes since v0.32.4
— the minor bump tags the close of the multi-week component-contract
migration (see the v0.32.1 → v0.32.4 entries) as a single milestone.

## v0.32.4 — 2026-05-03

Maintenance release. No user-visible changes — closes the internal
component-contract migration: every Phoenix function-component
attribute in the app now carries a typed module or a documented
waiver, and a Credo check (`TypedComponentAttrs`) is now active to
prevent regression. Future contributors who add a `attr :foo, :map`
without explaining what it accepts will get a build-time nudge to
either tighten the type or document why it's loose.

## v0.32.3 — 2026-05-03

Maintenance release. No user-visible changes — Phase 5 of the internal
component-contract migration: the entity detail panel (the modal that
opens when you click a card) and the modal shell that wraps it now
document every attribute they accept and tighten the season-expansion
state to a typed `MapSet`. No behaviour changes; the contracts make
future regressions in the detail UI easier to catch in tests.

## v0.32.2 — 2026-05-03

Maintenance release. No user-visible changes — Phase 3 of the internal
component-contract migration: the Library poster cards/toolbar and the
entire Upcoming releases zone (calendar, day detail, active shows,
tracked items, episode rows) now declare prose contracts on every
loose attribute and a typed struct for the "currently tracking" row,
so future regressions that omit a required field surface in tests
instead of in your browser.

## v0.32.1 — 2026-05-03

Maintenance release. No user-visible changes — Phase 4 of the internal
component-contract migration: the Track New Releases modal, the
Downloads Activity table, and the diagnostic Console drawer now pass
typed structs and documented contracts to their components instead of
plain maps, so a future regression that omits a required field crashes
at the data layer (where it's catchable in tests) instead of silently
rendering broken UI.

## v0.32.0 — 2026-05-03

### Improved

- **Movies that belong to a TMDB collection now appear as the movie itself
  in your Library and on Home — not wrapped in a collection container —
  when you only own one movie from that collection.** Adding a single
  film from a multi-film franchise (for example, one *Sample Title Er* movie
  out of a TMDB-listed *Sample Mascot Collection*) used to surface as a
  one-item "collection" tile, which forced an extra click and didn't
  match the mental model. Single-movie cases now show as a regular
  movie tile across the Library, Home → Recently added, Home → Continue
  watching, and the Home hero. If you later add a second movie from the
  same collection, the two group back together as a multi-movie
  collection.

- **Continue watching now reflects what you're actually watching, even
  when a file is temporarily unavailable.** If you unmount a drive or
  move a file mid-session, the show or movie stays in your Continue
  watching list — your progress isn't erased by a transient file
  change. Movies, episodes, and standalone videos all behave the same
  way on this surface.

### Fixed

- **Clicking a single-movie collection tile now opens the movie's detail,
  not a collection wrapper.** Previously, even when the Library tile
  visually represented "the movie," clicking it opened the collection
  page (which contained one item). The tile and detail now agree on
  what's behind it.

## v0.31.1 — 2026-05-03

### Fixed

- **The detail modal on the Home page now stays in sync with playback.**
  If you opened a show or movie's detail card from the Home page, watched
  it, and closed the player, the modal still showed the pre-watch state —
  no updated play position, no "watched" indication, no "Watch again"
  button. Closing and reopening the modal worked around it. The modal
  now refreshes from playback events the same way it always did on the
  Library page.

## v0.31.0 — 2026-05-03

### Improved

- **Show titles on the Upcoming page now use the official logo where
  available.** Previously, only shows whose logo had already been
  fetched for the main Library card showed it on Upcoming — anything
  else fell back to plain typography, leading to a mixed look. The
  logo is now fetched and stored alongside the rest of the metadata
  when a tracked show or movie refreshes, so the visual treatment is
  consistent across pages.

### Fixed

- **"Queue all" on the Upcoming page now re-arms grabs that were
  previously cancelled or marked as failed.** Before, any release that
  had a terminal grab on record was silently treated as "already in
  progress," so a cancelled or abandoned download couldn't be retried
  from the Queue All button — the toast claimed success while nothing
  actually happened. The action now distinguishes between in-flight
  searches, completed grabs, and terminal states, re-queues the
  terminal ones, and reports an accurate summary (e.g. "Queued 2,
  re-armed 1, 3 already grabbed").

## v0.30.3 — 2026-05-02

Maintenance release. No user-visible changes — closes out the internal
component catalog (Phoenix Storybook) initiative: every component is
now either covered, deliberately skipped with a reason, or has a
static-example placeholder. Three rendering bugs surfaced during the
final review were fixed (a crashing list variation, a collapsed
poster-row layout in the catalog sandbox, and a modal that escaped
its preview block). The completed roadmap and design doc were
removed.

## v0.30.2 — 2026-05-02

Maintenance release. No user-visible changes — Phase 5 of the internal
component catalog (Phoenix Storybook) added stories for the library
poster card, toolbar, the home-page poster row, the upcoming-releases
zone, and the entity detail panel. Each story documents the
contract observations a future typed-attr migration will act on.

## v0.30.1 — 2026-05-02

Maintenance release. No user-visible changes — internal developer
catalog (Phoenix Storybook) was expanded with foundation pages,
deepened component stories, and a Credo check that prevents coverage
drift. A production build issue introduced by the catalog work was
fixed so future releases continue to ship cleanly.

## v0.30.0 — 2026-05-02

### Improved

- **Editing the image directory for a watched library now takes effect
  immediately.** When a watch entry's image directory lives on a
  separate drive, Media Centarr runs a small health monitor that
  watches that mount. Previously the monitor was started once at boot
  and would keep watching the old path until the next app restart if
  you edited it from Settings. Changing the image directory is now
  reconciled live alongside the watch directory itself — start a new
  monitor for the new path, stop the one for the old.

### Fixed

- **Library lookups by nil identifiers no longer match the wrong row.**
  Several internal helpers that look up entities by key didn't guard
  against a `nil` key, which can happen when a record's optional FK is
  unset. The default Ecto behaviour for that case treats `nil` as a
  match against any nullable column, which could quietly load an
  unrelated record. The helpers now refuse `nil` keys and return
  not-found, eliminating a class of silent corruption that mostly
  hadn't been observed but could surface during cleanup cascades or
  bulk operations.

## v0.29.2 — 2026-05-01

### Fixed

- **Drives mounted after Media Centarr starts are now picked up
  automatically.** If your media drive came online after Media Centarr
  had already booted — typical after a reboot, where the app starts
  before an external or network drive finishes mounting — the
  watcher would attach to the empty mountpoint and never notice when
  the real filesystem appeared on top of it. The library would stay
  in placeholder mode until you restarted the app or hit "Scan
  directories" by hand. The watcher now detects when the filesystem
  under a watched directory has changed and re-attaches on its own,
  which also re-resolves artwork for every entity on the drive.

## v0.29.1 — 2026-05-01

### Improved

- **Coming Up marquee polish.** Secondary tiles in the Coming Up section
  on the home page now anchor their show logos at the bottom-left with
  a diagonal scrim, so they stay legible on bright artwork instead of
  washing out. The redundant "Scheduled" badge that appeared on every
  tile is gone — the badge is reserved for states that actually mean
  something different, like Grabbed, Downloading, and Pending. When
  only one other show is upcoming alongside the hero, the tile no
  longer stretches to fill the full column height; it sits at a
  natural 16:9 with breathing room above and below.

## v0.29.0 — 2026-05-01

> **UI overhaul in progress this week.** A complete pass over the visual
> design is shipping in small increments — every release this week is a
> noticeable step up for mouse-driven use. Keyboard and gamepad navigation
> are paused while the UI settles and resume next week; if you drive Media
> Centarr from the couch, hold off on updating, or update and accept that
> some focus rings and shortcut behaviour will be temporarily off.

### Improved

- **Show logos in Coming Up.** The Coming Up marquee on the home page
  now displays each show's logo when one is on file, falling back to
  refined typography otherwise.

- **Show logos on Upcoming Active cards.** The Active section on the
  Upcoming page does the same — show logos lead the card, with the
  show name as the fallback.

- **Continue Watching breathing room.** Continue Watching cards on the
  home page now have a small extra gap between them so they're easier
  to scan, and the cards no longer scale-grow on hover.

- **Tighter Downloads activity.** Long groups in the Downloads activity
  list collapse when there are many entries, so a single noisy series
  no longer dominates the view.

- **Searches show file size.** The featured row in an acquisition
  search result now shows file size at a glance.

- **Post-grab Downloads UX.** The Downloads page tightens up after you
  pick a result and trigger a grab — fewer extra clicks to confirm
  what just happened.

- **Better stalled vs queued signal.** Acquisition shows a clearer
  difference between a download that's actively waiting in the queue
  and one that's gone quiet, so you know when to nudge it.

### Removed

- **Light theme and theme switcher removed.** Media Centarr is now
  dark-only. The theme picker in the sidebar is gone. The dark theme
  is genuinely good and tuned for couch-distance reading; a future
  light theme will return only if it can match that bar. If you were
  on light, you'll see dark on next launch — your other preferences
  are unchanged.

## v0.28.1 — 2026-05-01

### Improved

- **Faster initial page rendering.** Library, Home, Upcoming, History,
  Review, Settings, and Downloads now skip the duplicate data fetch
  that previously ran on the first paint — pages reach their
  interactive state with less redundant work, most noticeable on
  larger libraries.

## v0.28.0 — 2026-04-30

### New

- **Searches survive navigation.** Acquisition searches and their
  results now persist when you leave the page. Start a search,
  navigate anywhere else in the app, and when you come back the
  query, results, and selections are right where you left them.
  Searches reset only when the server restarts.

### Improved

- **Cinematic detail modal on the home page.** The home page detail
  panel now opens as a single-scroll cinematic surface — the
  same controls (Play, Mark watched, seasons, tracking) presented
  in a more immersive page-style layout.

- **Coming Up marquee on the home page.** A new cinematic marquee
  highlights upcoming releases on the home page, with sharper
  artwork rendering for hero and card images throughout the page.

## v0.27.5 — 2026-04-30

### Improved

- **Detail panel opens on the home page.** Clicking a card in
  Continue Watching or Recently Added now opens the title's
  detail panel right there on the home page — no more bounce to
  the Library page. Hit Play, mark watched, expand seasons,
  manage tracking; everything that worked in the Library detail
  panel works on the home page now.

- **Hero uses each title's logo when available.** The home page
  hero now displays the title's logo image when one is on file,
  with refined typography as the fallback for titles that don't
  have one.

- **Continue Watching card sizing tuned for distance.** Cards in
  the Continue Watching row are now sized for comfortable scanning
  from across the room.

- **Page-level atmosphere on the home page.** The backdrop fade and
  side dim now run the full length of the home page instead of
  ending at the hero, so the rows below sit on the same calm band.

### Fixed

- **Continue Watching no longer auto-plays on click.** Clicking a
  Continue Watching card now opens the detail panel and waits for
  you to hit Play — it was unexpectedly starting playback as soon
  as the panel appeared.

## v0.27.4 — 2026-04-29

### Fixed

- **Home page cards are clickable again.** Cards in the Continue
  Watching, Coming Up, and Recently Added rows on the Home page now
  open the title when you click them. Previously they rendered as
  static images that ignored clicks.

## v0.27.3 — 2026-04-29

### Changed

- **Hero backdrop top-aligned.** The Home page hero now anchors the
  backdrop image to the top of the card so faces and logos in the
  upper portion of the frame stay visible, instead of being pushed
  off the top by center-cropping. Card height is unchanged.

## v0.27.2 — 2026-04-29

### Changed

- **Home page row order.** Recently Added now sits above Coming Up.
  The new order is Hero → Continue Watching → Recently Added → Coming
  Up, putting "what's already on the box right now" before "what's
  coming later".

## v0.27.1 — 2026-04-29

### Fixed

- **Stranded files now self-recover.** A transient TMDB or network
  failure during ingestion used to drop affected files silently —
  the watcher had a row, but the file never reached the library and
  no review queue entry was created. The pipeline now re-emits these
  stranded files in two situations: on every BEAM start as part of
  the existing reconcile pass, and right after you save a new TMDB
  API key. Update a rejected key and stranded grabs reprocess on
  their own; no remsh required.

- **Rejected TMDB API keys are visible in the Console.** A 401 / 403
  from TMDB now logs at error level under the `:tmdb` component
  instead of being buried as a generic `:pipeline` warning, so a
  bad or expired key is immediately obvious in the Console drawer.

## v0.27.0 — 2026-04-29

### Removed

- **Heavy Rotation row.** The home page no longer shows a "most
  rewatched" row of poster cards with `Nx` badges. Continue Watching,
  Coming Up, and Recently Added remain. Rewatch counts still appear as
  badges on the [Watch History](/history) page.

### Fixed

- **Update modal no longer goes silent during install/restart.** Once
  the updater hit the install-and-restart phase, the cancel button
  vanished and the footer was empty while the BEAM was actually
  restarting — easy to read as "stuck". The modal now shows a disabled
  "Installing…" button with a spinner for the rest of the run, so it's
  clear work is still in progress while the page reconnects.

## v0.26.2 — 2026-04-29

### Fixed

- **Console drawer now follows the tail of the logs reliably.** The
  systemd journal tab could end up scrolled away from the live edge
  when the drawer was reopened — new entries arrive at the bottom but
  the panel was sometimes left at the top. Opening the drawer now
  forces both the app log and the systemd journal back to their live
  edge, and stream resets (from tab or filter changes) re-pin too.

## v0.26.1 — 2026-04-29

### Improved

- **Search reliability under load.** Prowlarr searches now allow 60
  seconds to return (up from 30), so a slow indexer no longer trips
  the timeout on healthy hosts. The app also limits acquisition work
  to 3 concurrent searches at a time — batching a whole season used
  to fan out 10 simultaneous queries through one VPN tunnel, which
  cascaded into per-search timeouts. Whole-season grabs now finish
  reliably, just at a steadier pace.

## v0.26.0 — 2026-04-29

### New

- **Prowlarr search retry.** When a manual search times out on one or
  more indexers, each failed group now shows a per-group **Retry**
  link, and a footer **Retry N timeouts** button appears once all
  searches finish. The bulk button only retries true timeouts, so
  config errors (connection refused, 401, etc.) won't be silently
  re-thrown at the indexer.

- **Detail panel surfaces more from TMDB.** Movies and TV shows now
  show tagline, studio / network, original language, country of
  production, and vote count alongside the existing reception data.
  A new "reception" card groups score and votes for an at-a-glance
  read.

### Improved

- **Home page redesign.** The landing page is now full-bleed
  cinematic: a fluid 16:9 hero with a two-axis gradient and bottom
  fade, larger typography, and rows that scroll horizontally with
  snap. Cards lift, brighten, and pop forward on hover.

- **Continue Watching matches the Library's in-progress filter.**
  Earlier the home row dropped titles whose files had moved off disk
  and didn't include TV or movie series that still had episodes to
  watch. Both surfaces now show the same in-progress set.

- **Coming Up now shows the next 90 days, scrollable.** Up to 30
  upcoming items (was 8, was capped at this week). The row was
  renamed from "Coming Up This Week" to "Coming Up".

- **More content per row.** Continue Watching shows up to 24 (was 8),
  Recently Added 30 (was 16), and Heavy Rotation 30 (was 8).

## v0.25.0 — 2026-04-28

### New

- **The home page is now a cinematic landing.** Opening Media Centarr
  lands you on `/` — an assembled page with five rows: a rotating Hero,
  your in-progress Continue Watching, Coming Up This Week, Recently
  Added, and Heavy Rotation. Each row hides itself when there's nothing
  to show. Old `/?zone=continue` bookmarks redirect here.

- **Upcoming has its own page at `/upcoming`.** What used to live as a
  tab on the old Library is now a focused page combining the month
  calendar, tracked items, active shows, and a recent-changes feed. Old
  `/?zone=upcoming` bookmarks redirect.

- **Coming Up cards show live grab status.** Releases on the home page
  and the Upcoming page decorate themselves with a real-time badge —
  *Grabbed* (already acquired), *Searching* (Prowlarr is looking now),
  *Pending* (no acceptable release yet, will retry), or *Scheduled* (no
  grab armed yet). The badge updates automatically as the acquisition
  pipeline progresses.

- **Heavy Rotation row.** The home page surfaces the titles you actually
  rewatch. Each poster carries an `Nx` badge showing how many times
  you've finished it (`3×`, `5×`, …) — a more honest signal of what you
  love than a flat watched-recently feed.

- **Continue Watching, four cards plus "see all".** The home page row
  shows four backdrop cards with progress bars; "See all" opens the
  Library pre-filtered to in-progress titles via the new
  `/library?in_progress=1` deep-link.

- **Sidebar Watch / System groups.** The sidebar splits into **Watch**
  (Home, Library, Upcoming, History) at the top and **System**
  (Downloads, Status, Review, Settings) below — the cinematic surfaces
  visually separate from the operator surfaces.

### Improved

- **Library is now a single-purpose catalog browser.** Continue Watching
  and Upcoming, which used to share the Library as zone tabs, now have
  their own pages. `/library` is just the poster grid plus toolbar.

- **Faster page loads across the app.** Home, Library, Upcoming,
  History, and Downloads switched to targeted, section-specific
  reloaders. PubSub events that touch one row no longer trigger a
  full-page recompute, and broadcast bursts coalesce in a 200ms window.
  Hovering through the catalog feels snappier; arriving on `/history`
  with a long event log is materially quicker.

- **Watch history stats compute in SQL.** Hours Watched / Titles Watched
  / Current Streak and the 52-week heatmap now use database aggregates
  instead of streaming every event into Elixir — `/history` stays fast
  regardless of how much history you've built up.

- **Review page stays responsive while TMDB is slow.** Manual TMDB
  searches from the review queue run in a background task; the UI no
  longer locks up waiting for the API.

- **Library detail panel loads on demand.** Cast, crew, and file
  listings for a selected entity are fetched only when you open the
  panel, not on initial library page render — large libraries open
  noticeably faster.

### Fixed

- The library grid no longer comes up empty on initial mount in some
  setups — entries populate immediately on first connect.

- Orphaned entity records (left behind by partial deletions) are
  filtered out of the home page loaders, so they no longer crash
  Continue Watching or Recently Added when surfaced.

## v0.24.0 — 2026-04-26

### Improved

- **Downloads is now a single page.** What used to be split between the
  Download page (manual search) and the Auto-grabs page (background
  activity) has been collapsed into one. The sidebar now shows a single
  *Downloads* entry. Open it to see, top-to-bottom: what's transferring
  right now, every grab the system has tracked (auto and manual mixed),
  and the manual search form. Bookmarks to the old `/download/auto-grabs`
  URL redirect to the new page.

- **Manual grabs now show up in the activity timeline.** Previously,
  hitting *Grab* on a Prowlarr search result fired and forgot — there
  was no record of what you had asked for. Manual grabs are now tracked
  rows alongside auto-grabs, with a *manual* badge so you can tell them
  apart at a glance. The activity table also records the search query
  you typed so it's easier to recognise where each row came from.

- **Auto-acquisition defaults moved to a more sensible home.** The
  Settings → Release Tracking section used to host both the TMDB refresh
  interval *and* the auto-grab defaults (mode, quality, 4K patience).
  Auto-grab defaults now live next to the Prowlarr and download-client
  settings under Settings → Acquisition, where the rest of the
  acquisition behavior is configured. Release Tracking stays focused on
  what to track, not how to grab it.

## v0.23.0 — 2026-04-26

### New

- **Auto-grab releases as they become available.** When a movie or TV
  series you're tracking has a new release drop, Media Centarr can now
  search Prowlarr automatically and submit the best result to your
  download client — without you opening the Download page. Available
  whenever Prowlarr is connected. TV episodes are searched
  episode-by-episode (`Show Name S03E04`) with a season-pack fallback;
  movies use the title and release year.

- **Auto-grabs activity page.** A new **Auto-grabs** entry appears in
  the sidebar (next to Download) when Prowlarr is connected. It lists
  every active, snoozed, abandoned, or completed auto-grab with its
  attempt count, last outcome, and lifecycle status. Each row gives you
  a *Cancel* button while it's still searching, and *Re-arm* on grabs
  that gave up — useful when a release that was unfindable for a week
  finally seeds.

- **4K patience.** A new global preference (Settings → Release Tracking
  → *Auto-acquisition defaults*) lets you tell Media Centarr to wait
  for a 4K release to seed before falling back to 1080p. Default is
  48 hours — long enough to catch a slow 4K release without sitting on
  an unreplaceable episode forever. Set to 0 to grab whatever's
  available immediately.

- **Per-item auto-grab preferences.** Each tracked title now has its
  own override for mode (auto-grab on/off), minimum quality, maximum
  quality, 4K-patience hours, and a "prefer season packs" toggle for
  TV. The fields are wired through the Track and Item APIs today; a
  per-card UI gear icon will land in the next polish pass.

- **Configurable data directory.** Settings → Library now exposes a
  *Data directory* field that controls where Media Centarr stores
  caches that don't live in your watch directories — currently the
  poster and backdrop images for tracked titles. Defaults to the
  parent directory of the SQLite database. Files written by older
  versions still resolve via a legacy fallback, so flipping this
  doesn't strand existing images.

### Improved

- **Upcoming Releases broadcasts are now per-release.** When a tracked
  series has multiple newly-aired episodes in the same refresh cycle,
  each one is announced individually instead of one event per series.
  This is what enables episode-level auto-grab — and it also means the
  Upcoming Releases zone re-renders more precisely when only some of a
  show's pending episodes have aired.

- **Auto-grab retry strategy.** When a search comes back empty, the
  retry interval now grows exponentially (4h → 8h → 16h, capped at
  24h) instead of fixed 4-hour polls. Releases give up after 12 missed
  attempts (~one week at the cap) and surface as *Abandoned* on the
  Auto-grabs page with a *Re-arm* action — so a forgotten release
  doesn't poll Prowlarr forever, but you can revive it with one click
  if the situation changes.

- **Quieter Prowlarr-down behaviour.** When Prowlarr is unreachable
  during an auto-grab attempt, the failure no longer counts toward the
  abandonment budget. The grab snoozes for an hour and tries again,
  preserving its full retry allotment for the actual release-not-yet-
  seeded case.

- **Auto-grabs cancel themselves when their tracked title is removed.**
  Stop tracking a series and any in-flight auto-grabs for that series
  are cancelled with reason `item_removed`. No stray downloads after
  you change your mind about a show.

## v0.22.11 — 2026-04-26

### Fixed

- **Prowlarr *Test connection* now actually works on a healthy
  Prowlarr.** The previous test hit Prowlarr's `/api/v1/search`
  endpoint, which is not a connectivity probe — it's a live
  query that fans out to every configured indexer and routinely
  takes 20+ seconds to return on a perfectly healthy server. The
  short timeout introduced in v0.22.10 then made *every* test
  fail with a transport error, even when Prowlarr was reachable
  and the api key was correct. The button now hits
  `/api/v1/system/status` instead — a lightweight identity probe
  that returns 200 immediately when the URL is reachable and the
  key is valid, or 401 when the key is wrong, with a 5-second
  cap. Real searches and grabs use a more generous 30-second
  budget so slow indexers don't get clipped.

## v0.22.10 — 2026-04-26

### Fixed

- **Prowlarr *Test connection* gives up faster when the URL is wrong.**
  If you typed a Prowlarr URL that pointed nowhere reachable —
  wrong port, firewalled host, typo'd address — the Test button
  used to sit spinning for about a minute before reporting
  failure. The HTTP client retried three times by default, and
  each attempt waited the full 15-second timeout. The test now
  fails fast: a single attempt with a 5-second cap, no retries.
  Search and grab calls into Prowlarr inherit the same shorter
  budget, since Prowlarr is a local indexer that has no business
  taking that long to respond.

## v0.22.9 — 2026-04-26

### Fixed

- **Connection-test buttons no longer wipe your form.** Typing a
  Prowlarr URL, a download-client URL, or a TMDB API key into
  Settings → Acquisition or Settings → TMDB and clicking
  *Test connection* used to discard whatever you typed if the test
  came back unsuccessful — the form would silently revert to the
  previously-saved values. The Test button now saves your inputs
  *first*, then runs the test against them. Whether the test passes
  or fails, your typed values are kept. Saving never required a
  passing test, and still doesn't.

## v0.22.8 — 2026-04-25

### New

- **Repair missing images.** Settings → Library maintenance now
  detects artwork files that are missing from disk and re-downloads
  them from TMDB on demand. A badge in the section header shows
  the count; one button drains the queue. Until now, recovery from
  a partial image-cache loss meant rebuilding the whole library;
  this is the surgical alternative — works for any entity whose
  TMDB id is known (movies, TV series, episodes, movie series,
  video objects).

### Improved

- **Marketing screenshots restored at full 4K.** Click-through
  shots on [media-centarr.net](https://media-centarr.net/), the
  README, and the wiki are back. The 4K versions now live in a
  separate `media-centarr-assets` repo and load through jsDelivr's
  global CDN, so they render fast worldwide and the main repo
  stops accumulating multi-megabyte PNGs every release.

- **Showcase seeder is more robust.** Image-download failures
  during `mix seed.showcase` are now logged with the queue entry
  preserved, instead of silently leaving a broken row in the
  database. If a download fails at seed time, the new Repair
  button drains it without a re-seed.

## v0.22.7 — 2026-04-25

### Fixed

- **Marketing site screenshots restored to a working set.** The 4K
  click-through variants published in v0.22.5 were captured from a
  showcase instance whose TMDB data had been lost, so they were
  shipping as broken-image tiles on
  [media-centarr.net](https://media-centarr.net/). The v0.22.4
  screenshots are back in place; the 4K click-through feature is
  paused until a clean recapture lands.

- **Dev server no longer inherits production config.** Running
  `iex -S mix phx.server` or `mix phx.server` from a dev checkout
  now picks up `~/.config/media-centarr/media-centarr-dev.toml` (or
  falls back to dev defaults) instead of silently reading the
  installed production TOML — which was causing the dev instance to
  bind port 2160 and share the prod database. Only affects people
  running the app from source.

## v0.22.6 — 2026-04-25

### Improved

- **Missing image artwork now degrades gracefully.** When a poster,
  backdrop, logo, or episode thumbnail isn't on disk — partial
  download, unmounted storage, mid-flight cleanup — the UI shows a
  subtle dark tile shaped to the correct aspect ratio (2:3 for
  posters, 16:9 for backdrops/thumbnails, 4:1 for logos) instead of
  the browser's native broken-image glyph. Your library grid stays
  aligned through any transient image-cache state.

## v0.22.5 — 2026-04-24

Documentation / marketing release — no code changes affect the
installed app's behavior.

### Improved

- **Screenshots on the landing page, README, and wiki now link to
  4K-resolution versions.** Click any screenshot to open a crisp
  3840-pixel-wide capture of the same view in a new tab. A small
  "4K" badge appears on hover on the marketing site to confirm the
  linkout. The screenshot tour (`scripts/screenshot-tour`) now
  dual-renders both variants in a single run.

## v0.22.4 — 2026-04-24

Documentation / marketing release — no code changes affect the
installed app's behavior.

### Improved

- **Release Tracking screenshot now shows a populated calendar.**
  The landing-page Release Tracking tile captures `/?zone=upcoming`
  with thumbnails placed on multiple days across the current month —
  the visual pattern a user with actively-airing tracked shows sees
  in practice — instead of the near-empty calendar that real TMDB
  air dates (mostly months in the future) produced.

## v0.22.3 — 2026-04-24

Documentation / marketing release — no code changes affect the installed
app's behavior.

### Improved

- **Landing page and wiki now showcase the Upcoming zone and the
  Download page properly.** The Release Tracking screenshot on the
  project site and wiki now captures `/?zone=upcoming` with a real
  calendar of announced upcoming films and TV instead of a
  Recent-Changes proxy. The Download screenshot shows
  a live queue of downloads and the search screenshot shows results
  for a public-domain title.

## v0.22.2 — 2026-04-24

### Improved

- **Faster startup and image pipeline.** Three N+1 query loops are now
  batched into single `WHERE IN` queries. Config loading at app start
  goes from ~12 SELECTs to 1; image-download batch completions go from
  20 UPDATEs per batch to 1; image-download failure handling collapses
  to at most 2 queries regardless of batch size. No behaviour change —
  just less database chatter on every startup and every image batch.

## v0.22.1 — 2026-04-24

### Improved

- **Settings page sections can be deep-linked via URL.** Opening
  `/settings?section=acquisition` jumps straight to the Acquisition
  tab; appending `#settings-prowlarr` or `#settings-download-client`
  scrolls to the specific form. Useful for bookmarks and for
  documentation that points at a specific setting.
- **Project website and wiki show the product on every major page.**
  The marketing site and the GitHub wiki now include screenshots of
  the library grid, movie/TV detail, review queue, status, watch
  history, download, console, and every major settings section —
  replacing broken image links and empty documentation pages.

## v0.22.0 — 2026-04-24

### New

- **The Status page now summarises recent errors, and you can
  report them to the developer in one click.** Instead of a
  long list of every failed file, you see a count of errors in
  the last hour grouped by what actually went wrong (rate
  limits, permission denied, etc.) — at most the top three
  groups, so the page stays scannable. A **Report errors**
  button opens a modal that shows exactly what will be sent
  as a GitHub issue: an environment block (app version, OS,
  uptime), a fingerprint, a count, and up to five recent log
  lines. Paths, UUIDs, API keys, IP addresses, emails, and
  any URLs you've configured (Prowlarr, download clients) are
  automatically scrubbed before the preview is shown. Nothing
  is sent until you click **Confirm & open GitHub** — at
  which point a new browser tab opens on the Media Centarr
  repo with the title and body already filled in. Two users
  hitting the same bug will produce matching issue titles, so
  GitHub's duplicate detection can collapse them.

## v0.21.0 — 2026-04-24

### Fixed

- **The file watcher no longer crashes when you create
  or modify an excluded directory.** If you had an
  excluded folder (for example, a Captures dir) inside
  a watch directory, creating or touching that folder
  could silently kill the watcher so new media files
  stopped being detected until the app restarted. The
  watcher now handles those events cleanly.

### Improved

- **Changes to your excluded-directory list take effect
  immediately.** Adding or removing an entry in
  Settings → Library no longer requires a restart —
  the watcher picks up the change as soon as you save.

## v0.20.2 — 2026-04-22

### Improved

- **Text fields behave like ordinary text fields again.**
  Backspace now deletes the character to the left of the
  cursor instead of wiping the whole field, and Escape takes
  two presses before it clears what you typed — the first
  press just exits editing so you don't lose your work.
  Focused text fields also show a brighter ring while you're
  actively typing, so it's clear whether arrow keys will
  move the cursor or navigate the page.
- **No more misleading Prowlarr / download-client URL
  suggestions.** Those fields used to show
  `http://localhost:…` as placeholder text, which didn't
  apply to most setups and led to accidental copy-paste.
  The placeholders are gone — the fields are blank until
  you fill them.

### Fixed

- **Settings → Controls is keyboard- and gamepad-navigable.**
  The remap and clear buttons for every binding, the Reset
  options, and the Xbox/PlayStation glyph toggles are all
  reachable with arrow keys and the D-pad.
- **Settings → Library watch and excluded directory lists
  are navigable without a mouse.** The Add, Edit, Delete
  (and Confirm/Cancel) buttons on those lists are
  focusable, and the excluded-path input is part of the
  focus order.
- **Upcoming → Tracking rows accept keyboard and controller
  input.** Each tracked show or movie can be focused
  individually; press Enter (or A on the gamepad) to open
  the stop-tracking confirmation instead of hovering the
  row and clicking the X.

## v0.20.1 — 2026-04-22

### Fixed

- **Startup failures now report the real cause.** If something went
  wrong while Media Centarr was booting — a port collision, a missing
  config, a child that couldn't start — the log would often show a
  misleading "could not lookup Ecto repo" error instead of the
  underlying problem. The real failure is now the first (and only)
  error you see in the journal.

## v0.20.0 — 2026-04-22

### Improved

- **The play button turns into an "Offline" indicator when the file's
  storage isn't mounted.** Before, you could click play on content
  whose drive was offline and the click would silently fail. The
  button now disappears in favour of a muted pill the moment a watch
  directory goes unavailable, matching the way images already become
  placeholders for offline content. When the drive reconnects, the
  play button returns automatically.

### Fixed

- **Playback failures now tell you what went wrong.** Clicking play
  on a file mpv couldn't open — bad codec, stale mount, unreadable
  file — used to silently do nothing: no window, no error. You now
  get a flash message with the specific reason ("Failed to recognize
  file format.", "Error opening input file", etc.), and when the
  error looks like a missing file, a hint to check that your media
  drive is mounted. mpv's own diagnostic output is also captured into
  the Console drawer and the systemd journal, so playback issues are
  now diagnosable after the fact without re-running.

## v0.19.0 — 2026-04-22

### New

- **Watch History page is now keyboard- and gamepad-navigable.** The
  filter pills, search input, date badge, event list, and pagination
  all respond to arrow keys and the gamepad d-pad. The per-event
  delete button reveals itself when its row takes focus, so you no
  longer need a mouse to prune a mis-recorded watch.

### Improved

- **Clearing the library filter now returns focus to the grid.**
  Pressing Y (gamepad) or Backspace (keyboard) to clear the filter
  used to leave you sitting in the toolbar — you had to press Down
  to see your unfiltered library. Focus now follows the clear
  straight back into the grid.
- **The gamepad hint bar shows Play inside a detail modal.** When
  you have a movie or episode open, the bottom hint bar now reminds
  you that the Start button plays it, matching the hint you see in
  the grid.

## v0.18.1 — 2026-04-21

### Improved

- **TV series detail loads faster.** The first time you open a show
  with many seasons and episodes, the page now renders in a fraction
  of the previous time — the database layer was missing two indexes
  that made every show open trigger a full-table scan.
- **Library grid stays responsive during playback.** Progress updates
  while you're watching an episode no longer rebuild the entire grid
  behind the scenes; only the affected poster is refreshed. Libraries
  with hundreds of entries feel noticeably smoother.
- **Status page opens without hanging.** The /status page used to
  stall on first paint while it gathered stats, history, and storage
  measurements. Those now load in the background so the page renders
  immediately and fills in as the numbers arrive.
- **Track New Show modal opens faster.** The list of suggested shows
  is built from a single database query instead of loading everything
  into memory first.
- **Review page handles bulk approvals better.** Approving or
  dismissing many files in a row no longer rebuilds internal
  bookkeeping from scratch on every action.
- **Console drawer opens faster on big buffers.** If you've bumped the
  console buffer size above the default, opening the Console no
  longer copies the entire buffer up-front — only what you'll see,
  with the rest arriving live as new logs come in.
- **Releases refresh contends less with SQLite.** The periodic refresh
  of tracked shows now fans out only the TMDB fetches in parallel;
  the database writes happen one at a time, avoiding the occasional
  lock contention on slower disks.
- **Image backfill keeps TMDB busier.** The background image pipeline
  went from 4 to 8 concurrent workers, which cuts the time to
  populate artwork for a freshly-imported library nearly in half.
- **Acquisition queue processes more jobs at once.** The Oban
  acquisition queue went from 5 to 10 concurrent jobs for faster
  throughput when grabbing multiple releases.

## v0.18.0 — 2026-04-21

### Added

- **Capability gating on external integrations.** UI surfaces that depend
  on TMDB, Prowlarr, or the download client now only appear once you've
  explicitly tested that connection in Settings and it came back green.
  The Download sidebar entry stays hidden until Prowlarr tests green;
  the downloads queue panel hides (with a pointer to Settings) until
  the download client tests green; Track New Releases, the Rematch
  button in detail view, and Review's Search TMDB stay hidden until
  TMDB tests green. Tests are cleared automatically when you save new
  credentials, so changing a URL or key immediately re-hides the
  dependent features until you re-test.
- **TMDB "Test connection" button** on the Settings → TMDB page,
  matching the existing Prowlarr and download client pattern. Result
  persists with a relative-age display ("Connected · 3 min ago") and
  is cleared when the API key is saved.

## v0.17.0 — 2026-04-21

### Fixed

- **Detail view no longer closes when you click inside the Console
  drawer.** The dismiss-on-outside-click behavior is now scoped to
  the modal's backdrop rather than listening globally — clicks
  inside sibling overlays (Console, future popovers) stay
  self-contained. Applies to every modal: movie/show detail, Track
  New Show, delete confirmations, stop-tracking, cancel-download.

## v0.16.2 — 2026-04-21

Maintenance release — no user-visible changes. Restores a green CI
baseline (test isolation fix for systemd-supervised runners) and
renames an internal dev-only dependency.

## v0.16.1 — 2026-04-20

### Fixed

- **Detail view backdrop** now anchors to the top of the hero image
  instead of centering. When the source image is taller than the 21:9
  hero, the bottom crops away and the top of the composition is
  preserved — important for posters and title treatments that live near
  the top of the frame.

## v0.16.0 — 2026-04-20

### Added

- **Settings → Controls.** Remap every keyboard and gamepad binding.
  Each row has separate KEY and PAD columns; click the pencil to
  listen for a new key or pad button, clear to unset. Choose Xbox or
  PlayStation glyph styles. Reset per-category or all at once. New
  bindings take effect immediately without reload.

### Improved

- **Console component chips** now use a deliberate per-component color
  palette instead of randomly-assigned daisyUI semantic classes.
  Routine library logs no longer look like warnings, and faded-to-
  invisible chips are gone — every chip is distinct and readable in
  both themes.
- **Console → Systemd tab** now tails the live edge the way
  `journalctl -f` does: oldest entries at the top, newest at the
  bottom, scroll pinned to the bottom. Scroll up to read history;
  scroll back down and tail-follow resumes.

### Fixed

- **Settings → Controls column alignment.** KEY and PAD stay firmly
  aligned across every row in a category via a shared subgrid — longer
  keycaps ("Backspace") no longer push the surrounding columns around.

## v0.15.2 — 2026-04-19

### Improved

- **Documentation refreshed for the DB-managed-config world.** The
  README, GitHub Pages landing, contributor `docs/configuration.md`, and
  the public wiki (*Configuration File*, *Adding Your Library*,
  *Settings Reference*, *Prowlarr Integration*, *Download Clients*,
  *First Run*, *Troubleshooting*, *FAQ*) all now describe the current
  app-managed configuration flow. The shipped `defaults/media-centarr.toml`
  is documented as containing only `port` and `database_path`; every
  other setting is edited in *Settings* and persisted to the database.

## v0.15.1 — 2026-04-19

### Fixed

- **Settings → Library layout.** Watch-directory and excluded-directory
  rows no longer right-align paths or render the same path twice, and the
  images-directory line is hidden when it would just restate the
  default `{dir}/.media-centarr/images` location. Edit is now a pencil
  icon for visual parity with the trash icon next to it.
- **System → Storage path truncation.** The Database row stopped
  hard-cutting at 48 characters with a leading ellipsis — long paths now
  display in full and only collapse to a trailing CSS ellipsis when the
  viewport is genuinely too narrow.
- **System → "Watch directories" row** now opens *Settings → Library*
  instead of looping back to *System*.

### Improved

- **Settings sidebar url for System** is now `?section=system` (was
  `?section=overview`). Old bookmarks still work — a one-line redirect
  catches `?section=overview` and routes to `?section=system`.
- **System → Integrations** (was "Configuration") — the label now matches
  what the group actually contains: external-service readiness (TMDB,
  Prowlarr, Download Client, MPV).
- **System page** dropped the now-obsolete "Configuration" card whose
  subtitle claimed watch directories required editing `media-centarr.toml`
  and restarting. Watch directories are managed in the Library section.
- **Services → "Scan now"** uses the success tone per UIDR-003 (it
  sits alongside other action buttons like "Detect from Prowlarr").
- **TMDB → API Key** now includes a "get one at themoviedb.org" link
  below the input for first-time users.

## v0.15.0 — 2026-04-19

### New

- **Excluded directories are now managed in the app.** A new *Excluded
  Directories* card lives next to *Watch Directories* under *Settings →
  Library*. Add a path to skip a sub-tree inside one of your watch
  directories — handy for downloads-cache folders, trash bins, or any
  area with transient files you don't want indexed. Changes take effect
  immediately; no restart.

### Improved

- **All runtime configuration lives in the database.** Every setting
  that has a UI (TMDB key, Prowlarr, download client, MPV paths, extras
  and skip directory names, file-absence TTL, auto-approve threshold,
  release-tracking cadence, and excluded directories) is now edited
  exclusively in *Settings*. Your existing `~/.config/media-centarr/`
  TOML values are imported automatically on first boot, after which
  the TOML is no longer consulted for those keys — the DB is the
  single source of truth. Editing the TOML post-upgrade is a no-op;
  use the UI.
- **Tighter `media-centarr.toml`.** The shipped default config now
  contains only the two keys that genuinely have to live outside the
  database: the HTTP `port` and the `database_path` itself. Every
  other key was either migrated to the DB or deleted as unused
  (`recently_watched_count`, legacy `media_dir` fallback).

## v0.14.0 — 2026-04-19

### New

- **Watch directories are now managed in the app.** Open *Settings →
  Library → Watch Directories* to add, edit, or remove watch directories
  from the UI. No more editing the TOML config file or restarting the
  app — changes take effect immediately, starting or stopping the file
  watcher per directory. The dialog validates paths live (exists, is
  readable, not duplicated, not nested inside another configured
  directory) and previews how many video files and subdirectories it
  found. Each entry supports an optional display name and an advanced
  *images directory* override for putting the artwork cache on a
  separate (e.g. SSD) volume. Existing `watch_dirs` entries in your
  `media-centarr.toml` are imported automatically on first boot, after
  which the UI is the source of truth.

### Improved

- **Library scrolls all the way to the top when you reach the zone
  tabs.** Keyboard and gamepad up-navigation from the library grid now
  scrolls the page fully to the top when focus lands on the Continue
  Watching / Library / Upcoming tabs, instead of stopping flush with
  the tab row.

### Fixed

- **Dev builds no longer check GitHub for updates.** Development
  instances (running via `mix phx.server` or the dev systemd unit) skip
  the boot update check and the periodic six-hour check, and hide the
  Updates card in Settings. The in-app updater targets production
  binaries; dev builds update by rebuilding from source.

## v0.13.1 — 2026-04-19

### Improved

- **Clearer message when GitHub rate-limits update checks.** The
  anonymous GitHub API has a 60-requests-per-hour-per-IP cap; when we
  hit it the System page was showing a cryptic *"Update check error:
  HTTP 403"*. The updater now detects the rate-limit response (via
  `x-ratelimit-remaining`) and surfaces the friendlier *"GitHub rate
  limit reached. Try again after HH:MM UTC."* using the reset
  timestamp GitHub returns.
- **Last-known release stays visible during transient errors.** A
  failed check no longer clobbers the `latest_release` displayed on
  the card — the "See what's new" disclosure and the tag+date line
  now remain populated from the last successful check, with the error
  message shown alongside. No more brief "blank card" flash during a
  stale-to-fresh transition either.

## v0.13.0 — 2026-04-19

### New

- **Service card on Settings > System.** A new *Service* card shows the
  current systemd state (running / stopped / not installed / not
  running under systemd) as a coloured badge, and — when systemd is
  available — offers **Restart** and **Stop** actions with a
  confirmation dialog. Both actions use `systemctl --user --no-block`
  so they return immediately and the restart cycle completes
  asynchronously; the browser reconnects on its own when the BEAM is
  back.
- **Service details disclosure.** A *Show service details* toggle on
  the card reveals the full `systemctl --user status` output in a
  scrollable monospace panel — useful when triaging a failed restart
  or checking recent activity without leaving the page.

### Fixed

- **Image-downloader test flake.** `ImagesTest` and
  `ImageProcessorTest` both stubbed `Application.put_env(:media_centarr,
  :image_http_client, …)` globally. Under `async: true` their setups
  raced, causing the 404 test (and others) to occasionally see a
  stub from a neighbour — showing `{:image_open_failed, "Failed to
  find load buffer"}` instead of `{:http_error, 404, _}`. The
  override now lives in the process dict (per-process, auto-cleans on
  test exit) and sibling test files can no longer stomp on each
  other.

## v0.12.6 — 2026-04-19

### Fixed

- **Update-progress modal now covers the full page.** The modal was
  nested inside the Settings page's content grid, where its
  `position: fixed` backdrop was constrained by the surrounding flex
  layout. Moved it to the layout root — the same placement the rest
  of the app's modals use (`ModalShell.modal_shell`, `TrackModal`) —
  so the backdrop covers the entire viewport regardless of which
  settings section is active or how the page is scrolled.
- **Auto-restart at the end of an update now actually restarts the
  service.** The detached handoff shell runs under `env -i` for
  hygiene, which was stripping `XDG_RUNTIME_DIR` and
  `DBUS_SESSION_BUS_ADDRESS` — two variables `systemctl --user`
  needs to reach the user's systemd instance. Without them, the
  installer's `has_systemd_user` probe returned false, the unit
  never got reinstalled, and the service was never told to restart.
  The new release was staged correctly on disk, but the running BEAM
  kept serving the old version. The handoff now passes these vars
  through explicitly.

## v0.12.5 — 2026-04-19

### Improved

- **Status check-marks no longer look oversized.** The green ✓ and
  amber ⚠ indicators on the System page (Configuration card) and the
  update-progress modal are now the lighter `-mini` heroicon variants
  sized to match their adjacent text, instead of chunky `-solid`
  glyphs that sat visually above the baseline. Applied across every
  place these indicators show up.

## v0.12.4 — 2026-04-19

### Improved

- **Stuck-restart warning shows up faster.** The modal now waits
  6 seconds after the handoff fires before surfacing the diagnostic
  panel (was 30 seconds). A healthy restart completes in 2–3 seconds,
  so 6 is a comfortable buffer without making you stare at a dead
  spinner for half a minute.

## v0.12.3 — 2026-04-19

### Improved

- **Update progress modal shows the full checklist.** The apply dialog
  used to show one line that replaced itself on every phase transition.
  It now renders every step — *Downloading release*, *Extracting files*,
  *Installing and restarting* — as a persistent row that lights up and
  checks off as progress happens, so you can see where you are in the
  process at a glance.
- **Modal styling is correct.** The backdrop now covers the full
  viewport instead of leaving the page visible at the edges, and the
  panel uses the app's standard modal design (centered, clear dark
  backdrop with blur, scale-in animation).

### Fixed

- **"Restarting the service…" no longer hangs silently.** If the BEAM
  doesn't die within 30 seconds of the handoff being fired, the modal
  switches to a warning state showing the exact `systemctl --user
  restart media-centarr` command to run manually, with a copy button.
- **Handoff script now writes a diagnostic log.** The shell redirects
  its own stdout+stderr to `~/.cache/media-centarr/upgrade-staging/
  <version>-<random>/handoff.log` from its first instruction, so when
  an update doesn't finish cleanly you can see exactly how far the
  chain got. The redundant `nohup` wrapper was also removed —
  `setsid --fork` already creates a new session, and `nohup`'s stdio
  reopening was interfering with our redirect.

## v0.12.2 — 2026-04-19

### Fixed

- **Settings > System stuck showing an ancient release.** Manual and
  on-view update checks refreshed only the in-memory cache, while the
  durable `Settings.Entry` row kept whatever the scheduled cron last
  wrote. On every restart the old row re-hydrated the cache for 5
  minutes, so the "latest known" version could drift weeks behind
  reality. All check paths now dual-write — the two storage layers
  stay in sync — and the boot-time check fires unconditionally (the
  job's uniqueness constraint prevents piling on the cron).

## v0.12.1 — 2026-04-19

### Fixed

- **Download progress bar sat at 0% then jumped to 100%.** The updater
  now streams the release tarball and reports progress at every 1%, so
  the bar moves smoothly as the download proceeds. A short CSS
  transition on the bar itself (150ms ease-out) smooths the motion
  between percentage ticks.
- **"Update staged. Restarting the service…" got stuck forever.** The
  detached shell that hands control to the staged installer was losing
  its stdio to the closing Erlang port, which SIGPIPE'd the installer
  before `systemctl restart` fired. Fix: the handoff script redirects
  its own output to a log file in the staging directory, and the
  spawner now passes `:nouse_stdio` plus `setsid --fork` so the chain
  is fully detached before the port closes.

## v0.12.0 — 2026-04-19

### New

- **See what's new shows the full release notes.** The disclosure on
  the System card no longer truncates at 500 characters — it now
  renders the full release body in a contained, scrollable panel with
  smaller type so longer changelogs don't overwhelm the page.

### Improved

- **Settings sidebar.** The *Overview* page is now called *System*,
  matching what the card actually covers (version, updates, release
  notes). URLs and bookmarks are unchanged.
- **App card identity.** The tagline on the Media Centarr card has
  been replaced with the license and copyright line
  (*MIT License · © 2026 Shawn McCool*).

## v0.11.0 — 2026-04-19

### New

- **Escape hatches for when *Update now* fails.** The Updates card on
  Settings > Overview has a new *Prefer the terminal?* disclosure with
  three copy-button commands covering the common recovery paths
  (standard update, force-reinstall current version, full bootstrap).
  The failure dialog also shows the same fallback command inline so you
  can recover with a single copy-paste rather than hunting for docs.
- **`--force` on the CLI updater.** `media-centarr-install --update
  --force` reinstalls the current latest tag even when the version
  matches — useful when a previous in-app apply left partial state and
  you want to re-extract and re-migrate cleanly without bumping to a
  new release.
- **Troubleshooting section in the README.** A *When auto-update fails*
  block documents the recovery ladder (service restart → CLI update
  → `--force` → bootstrap reinstaller) so users who reach the README
  before the UI still find the fallback commands immediately.

## v0.10.2 — 2026-04-19

### Fixed

- **Retry after a failed update.** If *Update now* failed (network blip,
  bad checksum, anything), the next click reported *"an update is
  already in progress"* and stayed stuck until the service restarted.
  Retries now work correctly — a new attempt blows through the previous
  failure. The failure dialog also gains an explicit **Retry** button so
  you don't need to close and re-open.

## v0.10.1 — 2026-04-19

### Fixed

- **In-app updater failure.** *Update now* crashed with `Tarball
  rejected: tar_error ... :enoent` because the extractor was clearing
  its own staging directory — including the tarball it was about to
  read. The extractor now leaves the downloaded file in place and
  only tightens the directory permissions.

## v0.10.0 — 2026-04-19

### New

- **See what's new, right in Settings.** The Updates card on Settings >
  Overview now has a *See what's new* disclosure that expands to show
  the release notes for the latest version — no need to click through
  to GitHub to find out what changed.
- **Rich release notes on GitHub.** The release workflow now uses the
  real `CHANGELOG.md` entry as the GitHub release body, so the notes
  you see in-app and on GitHub are the same user-facing copy. No more
  generic "Linux x86_64 release" placeholders.

## v0.9.1 — 2026-04-19

### Fixed

- **Post-install URL.** The installer's success message showed the dev
  server's URL (`http://localhost:1080`) instead of the real production
  URL. It now prints `http://localhost:2160`, and honors a custom
  `port = NNNN` if you've set one in your `media-centarr.toml`.

## v0.9.0 — 2026-04-19

No user-facing changes in this release. Internal build-tooling cleanup
that completes the transition to in-app updates as the only supported
update path — the old `scripts/install` is gone, and the local release
script has been renamed to `scripts/preflight` to reflect its true role
as a pre-tag build check.

## v0.8.0 — 2026-04-19

### New

- **One-click updates.** Settings > Overview now has an *Update now* button
  that downloads, verifies, and installs the latest release. A progress
  modal shows what's happening, and the service restarts automatically
  when it's done.
- **Background update checks.** Media Centarr now checks for new releases
  every 6 hours and shows a notice on Settings > Overview when one is
  available — no need to click *Check for updates* to see if you're
  behind.
- **First-run prompts.** On a fresh install, the Library page links you
  straight to the *Configure library* settings when no watch folders
  are set up, and Settings > Overview reminds you to add a TMDB API key
  so artwork and metadata load.
- **Installer: autostart is now optional.** Pass `--no-service` to skip
  systemd setup, and use `media-centarr-install service install` or
  `service remove` to add or remove autostart later. Systems without
  a working systemd user session (WSL2 without systemd, some containers)
  install cleanly and print the manual start command.
- **Installer: clearer output.** Every install, update, and uninstall now
  prints what was changed on disk and how to undo it — no more hunting
  through docs for the right path to delete.
