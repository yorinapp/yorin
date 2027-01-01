//! Yorin desktop: the Tauri shell around the Svelte UI (plan §2). The Rust side owns state that matters;
//! M0 wires the window chrome, typed IPC, settings persistence and the updater.

mod account;
mod backups;
mod challenge;
mod commands;
mod continue_on;
mod desktop_settings;
#[cfg(debug_assertions)]
mod dev;
mod downloads;
mod jobs;
mod library_pins;
mod live_text;
mod manga;
mod media;
mod media_keys;
mod notify;
mod novels;
mod player;
mod power;
mod prefs;
mod presence;
mod send_to_tv;
mod setup_sync;
mod snapshot;
mod sync;
mod torrent;
mod tracking;
mod translation;
mod tray;
mod update_errors;
mod yorin_server;

use tauri_specta::{collect_commands, Builder};

/// The tauri-specta builder: every command the webview may call. `bindings.ts` is generated from it.
pub fn specta_builder() -> Builder<tauri::Wry> {
    Builder::<tauri::Wry>::new().commands(collect_commands![
        commands::app_info::<tauri::Wry>,
        window_glass,
        commands::settings_load::<tauri::Wry>,
        commands::settings_save::<tauri::Wry>,
        player::player_support,
        player::player_open::<tauri::Wry>,
        player::player_command,
        player::player_audio_devices,
        player::player_stats,
        player::player_close::<tauri::Wry>,
        player::player_surface::<tauri::Wry>,
        player::player_popout::<tauri::Wry>,
        player::player_popout_close::<tauri::Wry>,
        player::player_popout_open::<tauri::Wry>,
        player::player_expand::<tauri::Wry>,
        snapshot::dev_snapshot::<tauri::Wry>,
        snapshot::dev_log,
        library_pins::library_set_pinned::<tauri::Wry>,
        update_errors::update_errors_list,
        update_errors::update_errors_begin::<tauri::Wry>,
        update_errors::update_errors_finish::<tauri::Wry>,
        update_errors::media_update_title::<tauri::Wry>,
        update_errors::update_errors_retry::<tauri::Wry>,
        manga::commands::repos_list,
        manga::commands::repo_add,
        manga::commands::repo_preview,
        manga::commands::repo_remove,
        manga::commands::extensions_list,
        manga::commands::extension_install,
        manga::commands::extension_uninstall,
        manga::commands::sources_list,
        manga::commands::source_popular,
        manga::commands::source_latest,
        manga::commands::source_search,
        manga::commands::source_filters,
        manga::commands::manga_get,
        manga::commands::manga_refresh::<tauri::Wry>,
        manga::commands::manga_update_schedule,
        manga::commands::manga_set_fetch_interval,
        manga::commands::manga_chapters,
        manga::commands::library_update_preview::<tauri::Wry>,
        manga::commands::manga_set_never_update::<tauri::Wry>,
        manga::commands::library_release_dates,
        manga::commands::library_stored_series,
        manga::commands::manga_set_favorite::<tauri::Wry>,
        manga::commands::manga_source_info,
        manga::commands::manga_edit_save::<tauri::Wry>,
        manga::commands::manga_edit_reset::<tauri::Wry>,
        manga::commands::cover_preview,
        manga::commands::manga_set_excluded_scanlators::<tauri::Wry>,
        manga::commands::chapters_set_read::<tauri::Wry>,
        manga::commands::chapters_set_bookmark::<tauri::Wry>,
        manga::commands::chapters_mark_previous_read::<tauri::Wry>,
        manga::commands::library_list,
        manga::commands::library_search,
        manga::commands::categories_list,
        manga::commands::category_create,
        manga::commands::category_rename,
        manga::commands::category_delete,
        manga::commands::categories_reorder,
        manga::commands::manga_set_categories::<tauri::Wry>,
        manga::commands::library_remove::<tauri::Wry>,
        manga::commands::manga_remote_chapters,
        manga::commands::manga_migrate::<tauri::Wry>,
        manga::commands::reader_open::<tauri::Wry>,
        manga::commands::reader_save_progress::<tauri::Wry>,
        manga::commands::reader_set_bookmarks,
        manga::commands::history_list,
        manga::commands::stats_data,
        manga::commands::plan_series,
        manga::commands::plan_finishes,
        manga::commands::series_reading,
        manga::commands::reading_time_record,
        manga::commands::cover_data_url,
        manga::commands::habit_pin_exists,
        manga::commands::habit_pin_set,
        manga::commands::habit_pin_check,
        manga::commands::habit_pin_clear,
        manga::commands::history_remove,
        manga::commands::history_clear,
        manga::commands::updates_list,
        manga::commands::library_update_status,
        manga::commands::library_update_start::<tauri::Wry>,
        manga::commands::reading_pace_samples,
        live_text::live_text_status,
        live_text::live_text_download,
        live_text::live_text_read,
        translation::translation_settings_get,
        translation::translation_settings_set,
        translation::translation_languages,
        translation::translation_app_target,
        translation::translation_providers,
        translation::translation_key_status,
        translation::translation_key_set,
        translation::translation_models,
        translation::translation_detect_local,
        translation::translation_translate,
        translation::translation_test,
        translation::translation_cache_info,
        translation::translation_cache_clear,
        translation::translation_device_reply,
        translation::book::translation_book_start,
        translation::book::translation_book_cancel,
        translation::manga::translation_manga_page,
        translation::ocr::translation_ocr_sets,
        translation::ocr::translation_ocr_download,
        translation::ocr::translation_ocr_delete,
        translation::device::translation_device_pairs,
        translation::device::translation_device_download,
        translation::device::translation_device_delete,
        translation::device::translation_device_file,
        translation::llm::translation_ai_models,
        translation::llm::translation_ai_download,
        translation::llm::translation_ai_cancel,
        translation::llm::translation_ai_delete,
        translation::subtitles::translation_dev_session,
        translation::subtitles::translation_subtitle_start,
        translation::subtitles::translation_subtitle_cancel,
        send_to_tv::tv_invite,
        send_to_tv::tv_send,
        manga::commands::backup_preview,
        manga::commands::backup_restore::<tauri::Wry>,
        manga::commands::backup_export::<tauri::Wry>,
        manga::commands::local_import::<tauri::Wry>,
        manga::commands::dialog_pick_file,
        manga::commands::dialog_pick_folder,
        manga::commands::dialog_save_file,
        manga::commands::file_write_base64,
        manga::commands::open_external::<tauri::Wry>,
        manga::commands::challenge_open::<tauri::Wry>,
        media::commands::media_repos,
        media::commands::media_repo_add,
        media::commands::media_repo_preview,
        media::commands::media_repo_remove,
        media::commands::media_extensions,
        media::commands::media_extension_install,
        media::commands::media_sora_add,
        media::commands::hayase_preview,
        media::commands::hayase_add,
        media::commands::hayase_installed,
        media::commands::hayase_remove,
        manga::shims::shim_preview,
        manga::shims::shim_add,
        manga::shims::seanime_repo_add,
        manga::shims::seanime_repos,
        media::commands::media_extension_uninstall,
        media::commands::media_source_settings,
        media::commands::media_source_set_setting,
        media::commands::media_source_home,
        media::commands::media_catalog_page,
        media::commands::media_addon_browse,
        media::commands::media_addon_page,
        media::commands::media_addon_search,
        media::commands::media_search,
        media::commands::media_search_providers,
        media::commands::media_search_one::<tauri::Wry>,
        media::commands::stremio_addons,
        media::commands::stremio_preview,
        media::commands::stremio_install,
        media::stremio_import::stremio_import_snapshot,
        media::stremio_import::stremio_import_begin::<tauri::Wry>,
        media::stremio_import::stremio_import_retry::<tauri::Wry>,
        media::stremio_import::stremio_import_close::<tauri::Wry>,
        media::stremio_import::stremio_import_cancel::<tauri::Wry>,
        media::stremio_import::stremio_import_disconnect::<tauri::Wry>,
        media::stremio_import::stremio_import_start::<tauri::Wry>,
        yorin_server::yorin_server_status,
        yorin_server::yorin_server_set_enabled::<tauri::Wry>,
        yorin_server::yorin_server_configure::<tauri::Wry>,
        yorin_server::yorin_server_retry,
        yorin_server::yorin_server_reset_token,
        yorin_server::yorin_server_log,
        yorin_server::yorin_server_repos,
        yorin_server::yorin_server_repo,
        yorin_server::yorin_server_add_repo,
        yorin_server::yorin_server_remove_repo,
        yorin_server::yorin_server_extension::<tauri::Wry>,
        yorin_server::yorin_server_set_other_titles::<tauri::Wry>,
        yorin_server::yorin_server_repo_summary,
        media::commands::stremio_remove,
        media::commands::stremio_set_enabled,
        media::commands::stremio_reorder,
        media::jellyfin::media_servers,
        media::torbox::torbox_status,
        media::torbox::torbox_account,
        media::torbox::torbox_connect,
        media::torbox::torbox_disconnect,
        media::jellyfin::media_server_add,
        media::jellyfin::media_server_remove,
        media::jellyfin::media_server_home,
        media::jellyfin::media_server_status,
        media::jellyfin::media_server_library,
        media::shares::media_shares,
        media::shares::media_share_add,
        media::shares::media_share_remove,
        media::shares::media_share_folder,
        manga::aidoku::aidoku_settings,
        manga::aidoku::aidoku_setting_set,
        manga::suwayomi::suwayomi_servers,
        manga::suwayomi::suwayomi_test,
        manga::suwayomi::suwayomi_add::<tauri::Wry>,
        manga::suwayomi::suwayomi_remove::<tauri::Wry>,
        manga::suwayomi::suwayomi_refresh_sources::<tauri::Wry>,
        manga::suwayomi::suwayomi_extensions,
        manga::suwayomi::suwayomi_extension_action::<tauri::Wry>,
        media::nuvio::plugin_repos,
        media::nuvio::plugin_preview,
        media::nuvio::link_text,
        media::nuvio::mihon_store_peek,
        media::nuvio::plugin_add,
        media::nuvio::plugin_update,
        media::nuvio::plugin_remove,
        media::nuvio::plugin_set_enabled,
        media::commands::media_open,
        media::commands::media_details,
        media::commands::media_refresh::<tauri::Wry>,
        media::commands::media_episodes,
        media::commands::media_similar,
        media::commands::media_set_favorite::<tauri::Wry>,
        media::commands::media_set_seen::<tauri::Wry>,
        media::commands::media_mark_previous_seen::<tauri::Wry>,
        media::commands::media_library,
        media::commands::media_continue,
        media::commands::media_categories,
        media::commands::media_category_create,
        media::commands::media_category_set_section::<tauri::Wry>,
        media::commands::media_category_rename,
        media::commands::media_category_delete,
        media::commands::media_categories_reorder,
        media::commands::media_set_categories::<tauri::Wry>,
        media::commands::media_library_remove::<tauri::Wry>,
        media::commands::media_streams,
        media::commands::media_streams_live,
        media::commands::media_play,
        media::commands::media_refresh_stream,
        media::commands::media_play_intro,
        media::commands::media_report_progress::<tauri::Wry>,
        media::commands::media_more_subtitles,
        media::commands::media_end_session,
        media::commands::media_torrent_status,
        novels::books::novel_book_search,
        novels::books::novel_book_discover,
        novels::books::novel_copy_places,
        novels::books::novel_find_copy,
        novels::books::novel_attach_book::<tauri::Wry>,
        novels::details::novel_details,
        novels::details::novel_details_refresh,
        novels::details::novel_details_search,
        novels::details::novel_details_link,
        novels::details::novel_details_unlink,
        novels::details::novel_cover_modes,
        novels::details::novel_cover_mode_set,
        novels::details::novel_catalog_cover,
        novels::commands::novel_repos,
        novels::commands::novel_repo_add,
        novels::commands::novel_repo_preview,
        novels::commands::novel_repo_remove,
        novels::commands::novel_repo_refresh,
        novels::commands::novel_catalog,
        novels::commands::novel_plugin_install,
        novels::commands::novel_plugin_uninstall::<tauri::Wry>,
        novels::commands::novel_sources,
        novels::commands::novel_source_filters,
        novels::commands::novel_source_settings,
        novels::commands::novel_source_setting_set,
        novels::commands::novel_source_settings_reset,
        novels::commands::novel_source_browser_hosts,
        novels::commands::novel_source_browser_host_set,
        novels::commands::novel_challenge_auto,
        novels::commands::novel_browse,
        novels::commands::novel_search,
        novels::commands::novel_filter_suggestions,
        novels::commands::novel_get,
        novels::commands::novel_refresh::<tauri::Wry>,
        novels::commands::novel_chapters,
        novels::annotations::novel_annotations,
        novels::annotations::novel_annotation_save,
        novels::annotations::novel_annotation_delete,
        novels::commands::novel_contents,
        novels::commands::novel_chapter_open,
        novels::commands::novel_save_position::<tauri::Wry>,
        novels::commands::novel_chapters_set_read::<tauri::Wry>,
        novels::commands::novel_chapters_set_bookmark::<tauri::Wry>,
        novels::commands::novel_chapters_mark_previous_read::<tauri::Wry>,
        novels::commands::novel_library,
        novels::commands::novel_set_favorite::<tauri::Wry>,
        novels::commands::novel_set_kind::<tauri::Wry>,
        novels::commands::novel_library_remove::<tauri::Wry>,
        novels::commands::novel_categories,
        novels::commands::novel_category_create::<tauri::Wry>,
        novels::commands::novel_category_rename::<tauri::Wry>,
        novels::commands::novel_category_delete::<tauri::Wry>,
        novels::commands::novel_categories_reorder::<tauri::Wry>,
        novels::commands::novel_set_categories::<tauri::Wry>,
        novels::commands::novel_history,
        novels::commands::novel_history_remove::<tauri::Wry>,
        novels::commands::novel_history_clear::<tauri::Wry>,
        novels::commands::novel_updates,
        novels::commands::novel_import::<tauri::Wry>,
        novels::commands::novel_remove_book::<tauri::Wry>,
        novels::bookfiles::novel_book_files,
        novels::bookfiles::novel_book_open_external::<tauri::Wry>,
        novels::bookfiles::novel_book_reveal::<tauri::Wry>,
        novels::fonts::novel_font_import::<tauri::Wry>,
        novels::fonts::novel_font_load::<tauri::Wry>,
        novels::fonts::novel_font_clear::<tauri::Wry>,
        novels::bookfiles::novel_book_file_download::<tauri::Wry>,
        novels::bookfiles::novel_book_file_cancel,
        novels::bookfiles::novel_trace,
        novels::opds::novel_opds_servers,
        novels::opds::novel_opds_server_save::<tauri::Wry>,
        novels::opds::novel_opds_server_remove::<tauri::Wry>,
        novels::opds::novel_opds_feed,
        novels::opds::novel_opds_search,
        novels::opds::novel_opds_add::<tauri::Wry>,
        novels::gutenberg::novel_gutenberg_list,
        novels::gutenberg::novel_gutenberg_details,
        novels::gutenberg::novel_gutenberg_add::<tauri::Wry>,
        torrent::torrent_vpn_status,
        torrent::torrent_free_space,
        media::commands::media_remember_stream,
        media::commands::media_pick_download_stream,
        media::commands::media_load_subtitle_file,
        media::commands::media_subtitlecat_search,
        media::commands::media_subtitlecat_files,
        media::commands::media_subtitlecat_load,
        media::commands::media_download_source,
        media::commands::media_forget_download_source,
        media::commands::media_hide_continue::<tauri::Wry>,
        media::commands::media_unhide_continue::<tauri::Wry>,
        media::commands::media_match_candidates,
        media::commands::media_set_match,
        media::commands::media_anilist_candidates,
        media::commands::media_link_anilist::<tauri::Wry>,
        media::commands::media_detect_anime::<tauri::Wry>,
        media::commands::media_move_to_anime::<tauri::Wry>,
        media::commands::media_watch_choices,
        media::commands::media_switch_source::<tauri::Wry>,
        tracking::commands::tracker_accounts,
        tracking::commands::tracker_login_start::<tauri::Wry>,
        tracking::commands::tracker_login_paste::<tauri::Wry>,
        tracking::commands::tracker_login_cancel,
        tracking::commands::tracker_login_password::<tauri::Wry>,
        tracking::commands::tracker_login_token::<tauri::Wry>,
        tracking::commands::tracker_logout::<tauri::Wry>,
        tracking::commands::track_get,
        tracking::commands::track_pull::<tauri::Wry>,
        tracking::commands::track_search,
        tracking::commands::track_bind::<tauri::Wry>,
        tracking::commands::track_update::<tauri::Wry>,
        tracking::commands::track_unbind::<tauri::Wry>,
        tracking::commands::track_undo::<tauri::Wry>,
        tracking::commands::track_retry::<tauri::Wry>,
        tracking::commands::track_retry_all::<tauri::Wry>,
        tracking::commands::track_catch_up::<tauri::Wry>,
        tracking::commands::track_library_import::<tauri::Wry>,
        tracking::commands::tracking_dashboard,
        tracking::import::tracker_import_preview,
        tracking::import::tracker_import_run::<tauri::Wry>,
        tracking::discover::discover_rows,
        tracking::discover::manga_recommendations,
        tracking::suggestions::suggestions_source,
        tracking::suggestions::suggestions_source_full,
        tracking::suggestions::suggestions_recommended,
        tracking::discover::discover_schedule,
        tracking::discover::discover_because,
        tracking::discover::discover_trending,
        tracking::see_all::discover_see_all_info,
        tracking::see_all::discover_see_all,
        tracking::discover::discover_tmdb_key_set,
        tracking::discover::discover_set_tmdb_key,
        tracking::titles::title_aliases,
        tracking::titles::title_aliases_refresh::<tauri::Wry>,
        downloads::commands::downloads_list,
        downloads::commands::downloads_for,
        downloads::commands::downloads_enqueue::<tauri::Wry>,
        downloads::commands::downloads_pause::<tauri::Wry>,
        downloads::commands::downloads_resume::<tauri::Wry>,
        downloads::commands::downloads_delete::<tauri::Wry>,
        downloads::commands::downloads_delete_title::<tauri::Wry>,
        downloads::commands::downloads_pause_all::<tauri::Wry>,
        downloads::commands::downloads_reorder::<tauri::Wry>,
        downloads::commands::downloads_reveal::<tauri::Wry>,
        downloads::commands::downloads_storage::<tauri::Wry>,
        downloads::commands::cache_clear::<tauri::Wry>,
        downloads::commands::downloads_hold,
        downloads::commands::core_prefs_get,
        downloads::commands::core_prefs_set::<tauri::Wry>,
        backups::backups_status::<tauri::Wry>,
        backups::backup_now::<tauri::Wry>,
        jobs::reminders_list,
        jobs::reminder_set,
        jobs::reminder_remove,
        jobs::notifications_test::<tauri::Wry>,
        sync::sync_status,
        sync::sync_now::<tauri::Wry>,
        sync::sync_hint,
        sync::sync_forget_device::<tauri::Wry>,
        media_keys::media_keys_update::<tauri::Wry>,
        account::account_status::<tauri::Wry>,
        account::account_set_enabled::<tauri::Wry>,
        account::account_sign_in::<tauri::Wry>,
        account::account_complete_link::<tauri::Wry>,
        account::account_cancel_sign_in::<tauri::Wry>,
        account::account_qr_start::<tauri::Wry>,
        account::account_approve,
        account::account_sign_out::<tauri::Wry>,
        account::account_delete::<tauri::Wry>,
        account::account_export,
        account::account_profile_update::<tauri::Wry>,
        account::account_devices,
        account::account_device_remove,
        account::account_sync_now::<tauri::Wry>,
        setup_sync::setup_status::<tauri::Wry>,
        setup_sync::setup_set_enabled::<tauri::Wry>,
        setup_sync::setup_retry::<tauri::Wry>,
        setup_sync::setup_skip::<tauri::Wry>,
        setup_sync::setup_languages::<tauri::Wry>,
        setup_sync::setup_source_choices::<tauri::Wry>,
        account::account_redeem_invite::<tauri::Wry>,
        account::account_friends,
        account::account_friend_request,
        account::account_friend_accept,
        account::account_friend_remove,
        account::account_inbox,
        account::account_recommendation_seen,
        account::account_feed,
        account::account_recommend,
        account::account_open_item,
        continue_on::continue_on_cards::<tauri::Wry>,
        continue_on::continue_on_dismiss::<tauri::Wry>,
        continue_on::continue_on_open,
        continue_on::continue_on_hint::<tauri::Wry>,
        continue_on::continue_on_set_sharing::<tauri::Wry>,
        continue_on::continue_on_set_show::<tauri::Wry>,
        continue_on::continue_on_reader_closed::<tauri::Wry>,
        presence::discord_status::<tauri::Wry>,
        presence::discord_reader_closed::<tauri::Wry>,
    ])
}

/// Where the generated TypeScript bindings live. Anchored to this crate, not the working directory, so a
/// debug binary started from anywhere writes to the right file.
pub const BINDINGS_PATH: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../src/lib/ipc/bindings.ts");

pub fn export_bindings(builder: &Builder<tauri::Wry>) -> Result<(), String> {
    builder
        .export(
            specta_typescript::Typescript::default()
                .header("// Generated by tauri-specta from src-tauri. Do not edit.\n"),
            BINDINGS_PATH,
        )
        .map_err(|e| e.to_string())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let builder = specta_builder();
    // Dev convenience only: a debug app launched outside the source tree (e.g. from Finder) can't write
    // there, and that must never stop the app from starting.
    #[cfg(debug_assertions)]
    if let Err(e) = export_bindings(&builder) {
        eprintln!("skipped exporting TypeScript bindings: {e}");
    }

    #[allow(unused_mut)]
    let mut context = tauri::generate_context!();
    #[cfg(debug_assertions)]
    dev::dev_identity(&mut context);
    #[cfg(debug_assertions)]
    dev::override_endpoint(&mut context);

    let browser_registry = std::sync::Arc::new(yorin_novel::browser::Registry::default());
    let browser_registry_state = browser_registry.clone();
    tauri::Builder::default()
        .manage(browser_registry_state)
        // A second launch focuses the running window; with the deep-link feature its tachiyomi:// URL (Windows,
        // Linux) reaches `on_open_url` below.
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            use tauri::Manager;
            if let Some(w) = app.get_webview_window("main") {
                let _ = w.unminimize();
                let _ = w.set_focus();
            }
        }))
        .plugin(tauri_plugin_deep_link::init())
        .plugin(
            tauri_plugin_window_state::Builder::default()
                // Browser-mode web views (`browser-*`) must stay hidden, and check windows (`challenge-*`) are
                // one-off: restoring a remembered state would show the hidden ones on top of the app.
                .with_filter(|label| !label.starts_with("browser-") && !label.starts_with("challenge-"))
                .build(),
        )
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_os::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_notification::init())
        // The one command pages in the hidden browser-mode windows may call (capabilities/browser.json).
        .plugin(yorin_browser_bridge::init(browser_registry))
        .register_asynchronous_uri_scheme_protocol("yorin", |ctx, request, responder| {
            use tauri::Manager;
            let Some(state) = ctx.app_handle().try_state::<std::sync::Arc<manga::MangaState>>() else {
                responder.respond(
                    tauri::http::Response::builder()
                        .status(503)
                        .body(Vec::new())
                        .unwrap_or_default(),
                );
                return;
            };
            let state = state.inner().clone();
            let path = request.uri().path().to_string();
            let query = request.uri().query().unwrap_or_default().to_string();
            tauri::async_runtime::spawn(async move {
                responder.respond(manga::protocol::handle(state, path, query).await);
            });
        })
        .register_asynchronous_uri_scheme_protocol("yorin-book", |ctx, request, responder| {
            use tauri::Manager;
            let Some(state) = ctx.app_handle().try_state::<std::sync::Arc<novels::NovelsState>>() else {
                responder.respond(
                    tauri::http::Response::builder()
                        .status(503)
                        .body(Vec::new())
                        .unwrap_or_default(),
                );
                return;
            };
            let state = state.inner().clone();
            let path = request.uri().path().to_string();
            let query = request.uri().query().unwrap_or_default().to_string();
            tauri::async_runtime::spawn(async move {
                responder.respond(novels::protocol::handle(state, path, query).await);
            });
        })
        .manage(std::sync::Arc::new(live_text::LiveTextState::default()))
        .manage(player::PlayerState::default())
        .manage(GlassState::default())
        .invoke_handler(builder.invoke_handler())
        .setup(move |app| {
            match_launch_background(app);
            builder.mount_events(app);
            init_manga(app)?;
            {
                use tauri::Manager;
                app.manage(translation::TranslationState::new(app.handle())?);
                app.manage(std::sync::Arc::new(translation::subtitles::SubtitleJobs::default()));
                app.manage(std::sync::Arc::new(translation::book::BookJobs::default()));
            }
            init_deep_links(app);
            init_background(app)?;
            presence::start(app.handle());
            notify::init(app);
            media_keys::init(app);
            apply_window_effects(app);
            name_nightly_window(app);
            #[cfg(debug_assertions)]
            dev::self_test(app.handle());
            #[cfg(debug_assertions)]
            dev::start_route(app);
            #[cfg(debug_assertions)]
            dev::scripted(app);
            Ok(())
        })
        .build(context)
        .expect("error while building Yorin")
        .run(|app, event| {
            // Every way out stops the server first: Cmd+Q and the tray's Quit (ExitRequested), the last window
            // closing, and the normal end (Exit). A SIGTERM/SIGINT to the app is handled in `quit_signals`.
            if let tauri::RunEvent::ExitRequested { .. } | tauri::RunEvent::Exit = event {
                use tauri::Manager;
                if let Some(s) = app.try_state::<std::sync::Arc<yorin_server::YorinServerService>>() {
                    s.shutdown();
                }
            }
            // Torrent data never outlives the app (kept data included).
            if let tauri::RunEvent::Exit = event {
                use tauri::Manager;
                // The Discord profile never outlives the app.
                presence::quit(app);
                if let Some(t) = app.try_state::<std::sync::Arc<torrent::TorrentService>>() {
                    t.quit();
                }
            }
        });
}

/// The nightly (`app.yorin.desktop.nightly`, `tauri.nightly.conf.json`) titles its window "Yorin Nightly". The config
/// can't: a `windows` array replaces the platform's whole one (macOS's overlay title bar included).
fn name_nightly_window(app: &tauri::App) {
    use tauri::Manager;
    if app.config().identifier.ends_with(".nightly") {
        if let Some(w) = app.get_webview_window("main") {
            let _ = w.set_title("Yorin Nightly");
        }
    }
}

/// Tracker logins come back as `tachiyomi://…` / `tachiyomi-ios://…`, Yorin account sign-ins and device approvals as
/// `yorin://auth-callback` / `yorin://login`.
///
/// Tracker logins come back as `tachiyomi://…` / `tachiyomi-ios://…` (the iOS app's public clients): macOS registers
/// the schemes from the bundle's Info.plist (`plugins.deep-link` in tauri.conf.json); Windows and Linux register
/// them at run time. Links arrive through `on_open_url` (and `get_current` when they launched the app).
fn init_deep_links(app: &tauri::App) {
    use tauri_plugin_deep_link::DeepLinkExt;
    #[cfg(any(windows, target_os = "linux"))]
    if let Err(e) = app.deep_link().register_all() {
        eprintln!("couldn't register the login URL schemes: {e}");
    }
    let handle = app.handle().clone();
    app.deep_link().on_open_url(move |event| {
        for url in event.urls() {
            open_link(&handle, url.as_str());
        }
    });
    if let Ok(Some(urls)) = app.deep_link().get_current() {
        for url in urls {
            open_link(app.handle(), url.as_str());
        }
    }
}

/// A deep link: the account's `yorin://` links first, then the trackers' login redirects.
fn open_link<R: tauri::Runtime>(app: &tauri::AppHandle<R>, url: &str) {
    if !account::deep_link(app, url) {
        tracking::commands::deep_link(app, url);
    }
}

/// Opens the database and network client, then loads installed extensions in the background.
fn init_manga(app: &tauri::App) -> Result<(), Box<dyn std::error::Error>> {
    use tauri::Manager;
    let data = app.path().app_data_dir()?;
    let cache = app.path().app_cache_dir()?;
    let _ = manga::shims::APP.set(app.handle().clone());
    let state = std::sync::Arc::new(manga::MangaState::open(data, cache).map_err(|e| e.to_string())?);
    challenge::WindowSolver::install(app.handle().clone(), &state.net);
    let media = std::sync::Arc::new(media::MediaState::new(
        state.db.clone(),
        state.net.clone(),
        state.data_dir.clone(),
        state.cache_dir.clone(),
    ));
    let tracking = std::sync::Arc::new(tracking::TrackingState::new(
        state.db.clone(),
        state.net.clone(),
        &app.path().app_config_dir()?,
    ));
    // Opt-in diagnostics for novel downloads (`YORIN_NOVEL_TRACE=1`): `<app log dir>/novel-trace.log`.
    yorin_novel::trace::init(app.path().app_log_dir().ok());
    let novels = std::sync::Arc::new(novels::NovelsState::new(
        state.db.clone(),
        state.net.clone(),
        state.data_dir.clone(),
        state.cache_dir.clone(),
    ));
    app.manage(state.clone());
    app.manage(media.clone());
    app.manage(std::sync::Arc::new(media::stremio_import::StremioImportState::new(
        media.net.clone(),
    )));
    let _ = novels.hosted.set(state.clone());
    app.manage(novels.clone());
    if let Some(registry) = app.try_state::<std::sync::Arc<yorin_novel::browser::Registry>>() {
        novels.attach_browser(app.handle().clone(), registry.inner().clone());
    }
    app.manage(tracking.clone());
    tracking::start_retry_loop(app.handle().clone(), tracking);
    std::thread::spawn(move || state.load_installed());
    std::thread::spawn(move || media.start());
    std::thread::spawn(move || novels.start());
    Ok(())
}

/// Downloads, the tray, notifications' background checks and automatic backups (M4).
fn init_background(app: &tauri::App) -> Result<(), Box<dyn std::error::Error>> {
    use tauri::Manager;
    let prefs = std::sync::Arc::new(prefs::Prefs::load(&app.path().app_data_dir()?));
    if prefs.get().sync.device_name.is_empty() {
        let _ = prefs.update(|p| p.sync.device_name = prefs::default_device_name());
    }
    let db = app.state::<std::sync::Arc<manga::MangaState>>().db.clone();
    let dl = std::sync::Arc::new(downloads::Downloads::new(db, prefs.clone(), app.path().app_data_dir()?));
    let _ = downloads::SHARED.set(dl.clone());
    app.manage(prefs.clone());
    app.manage(dl.clone());
    app.manage(std::sync::Arc::new(torrent::TorrentService::new(
        app.path().app_cache_dir()?.join("torrents"),
        prefs.clone(),
    )));
    if let Err(e) = tray::init(app.handle(), prefs.get().tray) {
        eprintln!("tray: {e}");
    }
    downloads::start(app.handle().clone(), dl);
    downloads::auto::start(app.handle().clone());
    jobs::start(app.handle().clone());
    backups::start(app.handle().clone());
    sync::start(app.handle().clone());
    account::start(app.handle());
    if let Err(e) = yorin_server::start(app.handle()) {
        eprintln!("yorin server: {e}");
    }
    if let Some(window) = app.get_webview_window("main") {
        let handle = app.handle().clone();
        window.on_window_event(move |event| {
            if let tauri::WindowEvent::Focused(focused) = event {
                if *focused {
                    account::focused(&handle);
                } else {
                    continue_on::focus(&handle, false);
                }
            }
        });
    }
    Ok(())
}

/// The window's colour before the webview paints: night (`backgroundColor` in tauri.conf.json), or the light
/// cream when the system is light, so the launch intro (LaunchIntro.svelte) starts without a flash.
/// Windows and macOS keep their transparent window instead: the effect (Mica, vibrancy) is the backdrop, the page
/// paints its own opaque colour over it until `data-vibrancy` turns on (app.html, app.css).
fn match_launch_background(app: &tauri::App) {
    #[cfg(target_os = "linux")]
    {
        use tauri::{window::Color, Manager, Theme};
        let Some(window) = app.get_webview_window("main") else {
            return;
        };
        if matches!(window.theme(), Ok(Theme::Light)) {
            let _ = window.set_background_color(Some(Color(0xF6, 0xF1, 0xE6, 0xFF)));
        }
    }
    #[cfg(not(target_os = "linux"))]
    let _ = app;
}

/// Whether the main window really got a translucent backdrop. The webview asks (`window_glass`) before it makes
/// the page transparent, so Windows 10 (no Mica) and Linux keep the solid look instead of a see-through window.
#[derive(Default)]
struct GlassState(std::sync::atomic::AtomicBool);

/// `true` when the main window's Mica (Windows 11) or vibrancy (macOS) is applied.
#[tauri::command]
#[specta::specta]
fn window_glass(state: tauri::State<'_, GlassState>) -> bool {
    state.0.load(std::sync::atomic::Ordering::Relaxed)
}

/// Translucent sidebar. Windows 11: Acrylic, the see-through blur of what's behind the window (Mica only tints with
/// the wallpaper and reads as solid); Windows draws it flat while the window is inactive. macOS: an NSVisualEffectView with the
/// Sidebar material under the webview. The result is logged: Tauri's own `set_effects` swallows it. Anything else,
/// or a failure (Windows 10 has no Mica), leaves `GlassState` false and the page solid.
fn apply_window_effects(app: &tauri::App) {
    use tauri::Manager;
    let Some(window) = app.get_webview_window("main") else {
        return;
    };
    // Acrylic only on Windows 11: Windows 10's Acrylic lags while the window moves, and a transparent window
    // without a working backdrop shows black there.
    #[cfg(target_os = "windows")]
    let result = if windows_build() >= 22000 {
        window_vibrancy::apply_acrylic(&window, None).map_err(|e| e.to_string())
    } else {
        Err(format!("Windows build {} has no Acrylic", windows_build()))
    };
    #[cfg(target_os = "macos")]
    let result = window_vibrancy::apply_vibrancy(
        &window,
        window_vibrancy::NSVisualEffectMaterial::Sidebar,
        Some(window_vibrancy::NSVisualEffectState::FollowsWindowActiveState),
        None,
    )
    .map_err(|e| e.to_string());
    #[cfg(not(any(target_os = "windows", target_os = "macos")))]
    let result: Result<(), String> = {
        let _ = &window;
        Err("no window effects on this platform".into())
    };
    match result {
        Ok(()) => {
            app.state::<GlassState>()
                .0
                .store(true, std::sync::atomic::Ordering::Relaxed);
        }
        Err(e) => tracing::warn!("window effect not applied, the window stays solid: {e}"),
    }
}

/// The Windows build number (22000 and later is Windows 11), from the registry; 0 when unknown.
#[cfg(target_os = "windows")]
fn windows_build() -> u32 {
    use std::os::windows::process::CommandExt;
    let out = std::process::Command::new("reg")
        .args([
            "query",
            r"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion",
            "/v",
            "CurrentBuildNumber",
        ])
        .creation_flags(0x0800_0000) // CREATE_NO_WINDOW: no console flashes
        .output();
    let text = out
        .map(|o| String::from_utf8_lossy(&o.stdout).into_owned())
        .unwrap_or_default();
    text.split_whitespace()
        .filter_map(|w| w.parse::<u32>().ok())
        .max()
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    /// `cargo test -p yorin-desktop export_bindings` regenerates `bindings.ts`; CI fails if it then differs.
    #[test]
    fn export_bindings() {
        super::export_bindings(&super::specta_builder()).expect("export bindings");
    }
}
