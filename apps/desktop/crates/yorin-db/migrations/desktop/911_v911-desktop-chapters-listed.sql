-- A title whose full chapter list this install has fetched at least once. A title that came over by sync has only the
-- chapters somebody read and `initialized = 0` until its details arrive; its first full list is the back catalogue (no
-- release), but a later list is not, even when the details never arrive.
CREATE TABLE desktop_manga_listed(
    manga_id INTEGER NOT NULL PRIMARY KEY REFERENCES mangas(_id) ON DELETE CASCADE
);
