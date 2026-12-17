## Yorin 0.22.24 (84)

Mihon manga and CloudStream extensions now run on the iPhone itself.

### New

- **Extensions on this iPhone (beta):** Mihon manga extensions run on the iPhone itself, without a server. Turn on **Run extensions on this iPhone** in Settings › Sources › Manga, then add a Mihon repository there. The app downloads the extension runtime once (about 42 MB) and checks it against Yorin's signature before using it. Some extensions may not work yet. Before this, it only existed in developer builds.
- **CloudStream on this iPhone (beta):** with **Run extensions on this iPhone** on, adding a CloudStream repository (Settings › Sources › Add) installs its extensions on the iPhone too, without a computer running Yorin Server. They appear as **This iPhone** under Yorin Server, and their titles come up in Browse and the player like any add-on. The first start after opening Yorin takes about half a minute.

### Fixed

- **Downloaded chapters in the wrong order:** with some sources, the pages of a downloaded chapter came back mixed up. Downloads now keep the chapter's order. Chapters downloaded before this update keep the wrong order until you delete and download them again.
