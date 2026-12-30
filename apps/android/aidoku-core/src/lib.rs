//! JNI for `mihon.feature.aidoku.AidokuNative`. Every call blocks; Kotlin calls them off the main thread.
//! Errors and panics become a `java.io.IOException`.

pub mod host;
pub mod service;

use std::{
    panic::{catch_unwind, AssertUnwindSafe},
    sync::{Arc, OnceLock},
};

use jni::{
    objects::{JByteArray, JClass, JObject, JString},
    sys::{jbyteArray, jlong, jstring},
    JNIEnv,
};
use serde_json::Value as Json;

use crate::{host::JniHost, service::Service};

static SERVICE: OnceLock<Service> = OnceLock::new();

fn throw(env: &mut JNIEnv, message: &str) {
    let _ = env.throw_new("java/io/IOException", message);
}

/// Runs `f`, turning a panic into an error.
fn guarded<T>(f: impl FnOnce() -> Result<T, String>) -> Result<T, String> {
    catch_unwind(AssertUnwindSafe(f)).unwrap_or_else(|p| {
        let text = p
            .downcast_ref::<String>()
            .cloned()
            .or_else(|| p.downcast_ref::<&str>().map(|s| s.to_string()))
            .unwrap_or_else(|| "panic".into());
        Err(format!("Aidoku engine error: {text}"))
    })
}

fn string(env: &mut JNIEnv, s: &JString) -> Option<String> {
    if s.is_null() {
        return None;
    }
    env.get_string(s).ok().map(String::from)
}

fn service() -> Result<&'static Service, String> {
    SERVICE
        .get()
        .ok_or_else(|| "The Aidoku engine is not started".to_string())
}

/// Hands a result back to Kotlin: its string, or an `IOException` and null.
fn reply(env: &mut JNIEnv, result: Result<Json, String>) -> jstring {
    match result {
        Ok(json) => match env.new_string(json.to_string()) {
            Ok(s) => s.into_raw(),
            Err(_) => std::ptr::null_mut(),
        },
        Err(e) => {
            throw(env, &e);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub extern "system" fn Java_mihon_feature_aidoku_AidokuNative_init<'l>(
    mut env: JNIEnv<'l>,
    _: JClass<'l>,
    host: JObject<'l>,
) {
    let result = guarded(|| {
        if SERVICE.get().is_some() {
            return Ok(());
        }
        let host = JniHost::new(&env, &host)?;
        let service = Service::new(Arc::new(host))?;
        let _ = SERVICE.set(service);
        Ok(())
    });
    if let Err(e) = result {
        throw(&mut env, &e);
    }
}

#[no_mangle]
pub extern "system" fn Java_mihon_feature_aidoku_AidokuNative_parseList<'l>(
    mut env: JNIEnv<'l>,
    _: JClass<'l>,
    data: JByteArray<'l>,
    list_url: JString<'l>,
) -> jstring {
    let bytes = env.convert_byte_array(&data).unwrap_or_default();
    let url = string(&mut env, &list_url).unwrap_or_default();
    let result = guarded(|| service::parse_list(&bytes, &url));
    reply(&mut env, result)
}

#[no_mangle]
pub extern "system" fn Java_mihon_feature_aidoku_AidokuNative_open<'l>(
    mut env: JNIEnv<'l>,
    _: JClass<'l>,
    aix: JByteArray<'l>,
    extra: JString<'l>,
) -> jstring {
    let bytes = env.convert_byte_array(&aix).unwrap_or_default();
    let extra = string(&mut env, &extra);
    let result = guarded(|| service()?.open(&bytes, extra.as_deref()));
    reply(&mut env, result)
}

#[no_mangle]
pub extern "system" fn Java_mihon_feature_aidoku_AidokuNative_probe<'l>(
    mut env: JNIEnv<'l>,
    _: JClass<'l>,
    id: jlong,
) -> jstring {
    let result = guarded(|| service()?.probe(id));
    reply(&mut env, result)
}

#[no_mangle]
pub extern "system" fn Java_mihon_feature_aidoku_AidokuNative_call<'l>(
    mut env: JNIEnv<'l>,
    _: JClass<'l>,
    id: jlong,
    method: JString<'l>,
    args: JString<'l>,
) -> jstring {
    let method = string(&mut env, &method).unwrap_or_default();
    let args = string(&mut env, &args).unwrap_or_default();
    let result = guarded(|| {
        let args: Json = if args.is_empty() {
            Json::Null
        } else {
            serde_json::from_str(&args).map_err(|e| e.to_string())?
        };
        service()?.call(id, &method, &args)
    });
    reply(&mut env, result)
}

#[no_mangle]
pub extern "system" fn Java_mihon_feature_aidoku_AidokuNative_image<'l>(
    mut env: JNIEnv<'l>,
    _: JClass<'l>,
    id: jlong,
    url: JString<'l>,
    image_url: JString<'l>,
) -> jbyteArray {
    let url = string(&mut env, &url).unwrap_or_default();
    let image_url = string(&mut env, &image_url).unwrap_or_default();
    match guarded(|| service()?.image(id, &url, &image_url)) {
        Ok(bytes) => env
            .byte_array_from_slice(&bytes)
            .map(|a| a.into_raw())
            .unwrap_or(std::ptr::null_mut()),
        Err(e) => {
            throw(&mut env, &e);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub extern "system" fn Java_mihon_feature_aidoku_AidokuNative_close<'l>(
    _: JNIEnv<'l>,
    _: JClass<'l>,
    id: jlong,
) {
    if let Ok(service) = service() {
        service.close(id);
    }
}
