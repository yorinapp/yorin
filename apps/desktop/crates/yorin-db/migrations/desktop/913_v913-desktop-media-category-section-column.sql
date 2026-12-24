-- Media category sections are synced and backed up now (`media_category.section`, added by v113-library-pins;
-- `contracts/fixtures/library/README.md`). Moves this computer's local sections into the column, then drops the old
-- side table. A category that already has a section (pulled from another device) keeps it. The update stamps the
-- sections as changed, so the next sync sends them to the other devices.
UPDATE media_category
SET section = (SELECT s.section FROM desktop_media_category_section s WHERE s.category_id = media_category._id)
WHERE section IS NULL AND _id IN (SELECT category_id FROM desktop_media_category_section);

DROP TABLE desktop_media_category_section;
