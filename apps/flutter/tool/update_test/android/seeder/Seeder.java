package app.yorin.updatetest;

import android.app.Application;
import android.app.Instrumentation;
import android.content.Context;
import android.content.SharedPreferences;
import android.database.sqlite.SQLiteDatabase;
import android.os.Bundle;
import android.util.Base64;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.HashSet;
import java.util.Iterator;
import java.util.Set;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Fills a native Yorin install with test data, inside the app's own process and uid: SQL into the databases the app
 * made on its first launch, SharedPreferences through the platform, secrets encrypted with the app's Keystore key as
 * `AndroidKeystoreSecretCipher` does, and files. The app's own code does not run meanwhile.
 */
public class Seeder extends Instrumentation {
    private static final String ALIAS = "shiori_media_source_settings";

    @Override
    public void callApplicationOnCreate(Application app) {
        // The app stays quiet while its data is written.
    }

    @Override
    public void onCreate(Bundle arguments) {
        super.onCreate(arguments);
        start();
    }

    @Override
    public void onStart() {
        Bundle result = new Bundle();
        try {
            Context app = getTargetContext();
            JSONObject seed = new JSONObject(asset("seed.json"));
            sql(app, seed.getJSONArray("databases"));
            preferences(app, seed.getJSONObject("preferences"));
            secrets(app, seed.getJSONObject("secrets"));
            files(app.getFilesDir(), seed.getJSONObject("files"));
            files(app.getExternalFilesDir(null), seed.getJSONObject("externalFiles"));
            result.putString("seed", "ok");
            finish(-1, result);
        } catch (Throwable error) {
            result.putString("seed", "failed: " + error);
            finish(1, result);
        }
    }

    private String asset(String name) throws Exception {
        try (InputStream in = getContext().getAssets().open(name)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[65536];
            for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
            return new String(out.toByteArray(), StandardCharsets.UTF_8);
        }
    }

    private void sql(Context app, JSONArray names) throws Exception {
        for (int i = 0; i < names.length(); i++) {
            String name = names.getString(i);
            File file = app.getDatabasePath(name + ".db");
            if (!file.exists()) throw new IllegalStateException(name + ".db was never created");
            try (SQLiteDatabase db = SQLiteDatabase.openDatabase(file.getPath(), null, SQLiteDatabase.OPEN_READWRITE)) {
                db.setForeignKeyConstraintsEnabled(true);
                db.beginTransaction();
                for (String statement : asset(name + ".sql").split(";\\s*\\n")) {
                    if (!statement.trim().isEmpty()) db.execSQL(statement);
                }
                db.setTransactionSuccessful();
                db.endTransaction();
            }
        }
    }

    /** `@main` is the app's own preference file. */
    private SharedPreferences.Editor editor(Context app, String file) {
        String name = file.equals("@main") ? app.getPackageName() + "_preferences" : file;
        return app.getSharedPreferences(name, Context.MODE_PRIVATE).edit();
    }

    private void preferences(Context app, JSONObject files) throws Exception {
        for (Iterator<String> it = files.keys(); it.hasNext(); ) {
            String file = it.next();
            SharedPreferences.Editor edit = editor(app, file);
            JSONObject values = files.getJSONObject(file);
            for (Iterator<String> keys = values.keys(); keys.hasNext(); ) {
                String key = keys.next();
                Object value = values.get(key);
                if (value instanceof Boolean) edit.putBoolean(key, (Boolean) value);
                else if (value instanceof Integer) edit.putInt(key, (Integer) value);
                else if (value instanceof Long) edit.putLong(key, (Long) value);
                else if (value instanceof Double) edit.putFloat(key, ((Double) value).floatValue());
                else if (value instanceof JSONArray) {
                    Set<String> set = new HashSet<>();
                    for (int i = 0; i < ((JSONArray) value).length(); i++) set.add(((JSONArray) value).getString(i));
                    edit.putStringSet(key, set);
                } else edit.putString(key, value.toString());
            }
            if (!edit.commit()) throw new IllegalStateException("could not save " + file);
        }
    }

    private void secrets(Context app, JSONObject files) throws Exception {
        for (Iterator<String> it = files.keys(); it.hasNext(); ) {
            String file = it.next();
            SharedPreferences.Editor edit = editor(app, file);
            JSONObject values = files.getJSONObject(file);
            for (Iterator<String> keys = values.keys(); keys.hasNext(); ) {
                String key = keys.next();
                edit.putString(key, encrypt(values.getString(key)));
            }
            if (!edit.commit()) throw new IllegalStateException("could not save " + file);
        }
    }

    private String encrypt(String plain) throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        SecretKey key = (SecretKey) store.getKey(ALIAS, null);
        if (key == null) {
            KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
            generator.init(new KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build());
            key = generator.generateKey();
        }
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, key);
        byte[] data = cipher.doFinal(plain.getBytes(StandardCharsets.UTF_8));
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(cipher.getIV());
        out.write(data);
        return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
    }

    private void files(File root, JSONObject files) throws Exception {
        for (Iterator<String> it = files.keys(); it.hasNext(); ) {
            String path = it.next();
            File file = new File(root, path);
            file.getParentFile().mkdirs();
            try (FileOutputStream out = new FileOutputStream(file)) {
                out.write(files.getString(path).getBytes(StandardCharsets.UTF_8));
            }
        }
    }
}
