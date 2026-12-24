//! Pins are stamped with the sync clock: device time plus the server offset from the last sync.

use yorin_account::{store, time};

#[test]
fn sync_clock_adds_the_server_offset() {
    let conn = yorin_db::open_in_memory().unwrap();
    let before = time::now_ms();
    let plain = store::sync_clock_ms(&conn).unwrap();
    assert!(plain >= before && plain < before + 5_000);

    store::meta_set(&conn, store::META_OFFSET, "60000").unwrap();
    let shifted = store::sync_clock_ms(&conn).unwrap();
    assert!(shifted >= before + 60_000 && shifted < before + 65_000);
}
