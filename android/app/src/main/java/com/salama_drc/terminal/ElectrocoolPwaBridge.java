package com.salama_drc.terminal;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.net.Uri;
import android.os.Bundle;
import android.util.Log;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Passerelle vers la plateforme ELECTROCOOL installée comme application depuis Chrome (PWA → WebAPK).
 *
 * Recherche de la WebAPK, dans l'ordre :
 *   1. WebAPK dont l'adresse (scope / start_url lus dans son manifeste) est sur le même domaine que l'adresse configurée ;
 *   2. WebAPK dont le nom contient « ELECTROCOOL » (nom de la PWA) — l'adresse configurée n'est alors pas nécessaire ;
 *   3. application qui gère l'adresse configurée (filtre d'intent de la WebAPK).
 * En mode kiosque (Device Owner), la WebAPK et son navigateur sont autorisés dans le verrouillage d'écran avant l'ouverture.
 * Retour vers le terminal : bouton « S » de la plateforme → salamaattendance://retour (voir AndroidManifest).
 */
final class ElectrocoolPwaBridge {
    private static final String TAG = "ElectrocoolPwa";
    private static final String META = "org.chromium.webapk.shell_apk.";
    private static final String DEFAULT_RUNTIME_HOST = "com.android.chrome";
    private static final String NOM_PWA = "ELECTROCOOL";
    private static final String CHEMIN_TECHNICIEN = "tableau-de-bord?source=kiosque";

    /** WebAPK trouvée : paquet, nom affiché et adresse à ouvrir. */
    static final class WebApk {
        final String packageName;
        final String label;
        final String scope;
        final String runtimeHost;

        WebApk(String packageName, String label, String scope, String runtimeHost) {
            this.packageName = packageName;
            this.label = label;
            this.scope = scope;
            this.runtimeHost = runtimeHost;
        }
    }

    private final Activity activity;
    private final MdmKioskManager kioskManager;

    ElectrocoolPwaBridge(Activity activity, MdmKioskManager kioskManager) {
        this.activity = activity;
        this.kioskManager = kioskManager;
    }

    /** Toutes les applications web installées par Chrome (ou un navigateur Chromium) visibles par le terminal. */
    List<WebApk> installedWebApks() {
        PackageManager pm = activity.getPackageManager();
        List<WebApk> list = new ArrayList<>();
        for (ApplicationInfo app : pm.getInstalledApplications(PackageManager.GET_META_DATA)) {
            String pkg = app.packageName;
            if (pkg == null || !(pkg.startsWith("org.chromium.webapk") || pkg.contains(".webapk"))) continue;
            Bundle meta = app.metaData;
            String scope = meta != null ? firstNonEmpty(meta.getString(META + "scope"), meta.getString(META + "startUrl")) : null;
            String host = meta != null ? meta.getString(META + "runtimeHost") : null;
            CharSequence label = pm.getApplicationLabel(app);
            list.add(new WebApk(pkg, label != null ? label.toString() : pkg, scope, isEmpty(host) ? DEFAULT_RUNTIME_HOST : host));
        }
        return list;
    }

    /** La WebAPK de la plateforme ELECTROCOOL, sinon null. */
    WebApk findPwa(String url) {
        List<WebApk> apks = installedWebApks();
        String host = hostOf(url);
        if (host != null) {
            for (WebApk w : apks) if (host.equalsIgnoreCase(hostOf(w.scope))) return w;
        }
        for (WebApk w : apks) {
            if (w.label.toUpperCase(Locale.ROOT).contains(NOM_PWA)) return w;
        }
        String handler = handlerPackage(url);
        if (handler != null) {
            for (WebApk w : apks) if (w.packageName.equals(handler)) return w;
            return new WebApk(handler, handler, url, DEFAULT_RUNTIME_HOST);
        }
        return null;
    }

    /** État pour l'écran du terminal (et diagnostic quand la plateforme n'est pas trouvée). */
    Map<String, Object> status(String url) {
        WebApk w = findPwa(url);
        Map<String, Object> m = new HashMap<>();
        m.put("installee", w != null);
        m.put("kiosque", kioskManager.isKioskEnabled());
        m.put("paquet", w != null ? w.packageName : null);
        m.put("nom", w != null ? w.label : null);
        m.put("adresse", w != null ? launchUrl(w, url) : (isHttps(url) ? url : null));
        List<String> trouvees = new ArrayList<>();
        for (WebApk a : installedWebApks()) trouvees.add(a.label + (a.scope != null ? " (" + a.scope + ")" : ""));
        m.put("applicationsWeb", trouvees);
        return m;
    }

    boolean openPwa(String url) {
        WebApk w = findPwa(url);
        if (w == null) {
            Log.w(TAG, "Plateforme ELECTROCOOL non installée (adresse configurée : " + url + ")");
            return false;
        }
        if (kioskManager.isKioskEnabled() && kioskManager.isDeviceOwner()) {
            kioskManager.allowInLockTask(w.packageName, w.runtimeHost);
        }
        String target = launchUrl(w, url);
        try {
            Intent intent = target != null ? new Intent(Intent.ACTION_VIEW, Uri.parse(target)) : activity.getPackageManager().getLaunchIntentForPackage(w.packageName);
            if (intent == null) return false;
            if (target != null) intent.addCategory(Intent.CATEGORY_BROWSABLE);
            intent.setPackage(w.packageName);
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            activity.startActivity(intent);
            Log.i(TAG, "Ouverture de " + w.packageName + " → " + target);
            return true;
        } catch (ActivityNotFoundException | SecurityException e) {
            Log.e(TAG, "Ouverture de la plateforme impossible", e);
            return false;
        }
    }

    /** Installation : ouvre l'adresse dans Chrome (refusé en mode kiosque, pour ne pas donner accès au navigateur). */
    boolean openInBrowser(String url) {
        if (!isHttps(url) || kioskManager.isKioskEnabled()) return false;
        Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
        intent.addCategory(Intent.CATEGORY_BROWSABLE);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        intent.setPackage(DEFAULT_RUNTIME_HOST);
        try {
            activity.startActivity(intent);
            return true;
        } catch (ActivityNotFoundException e) {
            intent.setPackage(null);
            try {
                activity.startActivity(intent);
                return true;
            } catch (ActivityNotFoundException | SecurityException e2) {
                return false;
            }
        }
    }

    /** Adresse ouverte : l'adresse configurée si elle est sur le domaine de la WebAPK, sinon le tableau de bord de la WebAPK. */
    private static String launchUrl(WebApk w, String url) {
        if (isHttps(url) && (w.scope == null || hostOf(url) != null && hostOf(url).equalsIgnoreCase(hostOf(w.scope)))) return url;
        if (w.scope == null) return null;
        Uri s = Uri.parse(w.scope);
        String base = s.getScheme() + "://" + s.getAuthority() + "/";
        return base + CHEMIN_TECHNICIEN;
    }

    private String handlerPackage(String url) {
        if (!isHttps(url)) return null;
        Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
        intent.addCategory(Intent.CATEGORY_BROWSABLE);
        @SuppressWarnings("deprecation")
        List<ResolveInfo> handlers = activity.getPackageManager().queryIntentActivities(intent, PackageManager.MATCH_ALL);
        for (ResolveInfo info : handlers) {
            if (info.activityInfo == null) continue;
            String pkg = info.activityInfo.packageName;
            if (pkg != null && (pkg.startsWith("org.chromium.webapk") || pkg.contains(".webapk"))) return pkg;
        }
        return null;
    }

    private static String hostOf(String url) {
        if (isEmpty(url)) return null;
        try {
            Uri u = Uri.parse(url);
            return u != null ? u.getHost() : null;
        } catch (Exception e) {
            return null;
        }
    }

    private static boolean isHttps(String url) {
        return url != null && url.toLowerCase(Locale.ROOT).startsWith("https://");
    }

    private static boolean isEmpty(String s) {
        return s == null || s.trim().isEmpty();
    }

    private static String firstNonEmpty(String a, String b) {
        return !isEmpty(a) ? a : (!isEmpty(b) ? b : null);
    }
}
