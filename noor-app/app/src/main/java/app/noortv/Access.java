package app.noortv;

import android.content.Context;
import android.content.SharedPreferences;

import java.security.SecureRandom;

/**
 * The phone page's password: a six-digit code beside the link. The link alone opens only a page that asks for the
 * code; the right code gives the phone a session (a part of the address), and everything else answers only under
 * that session. The family's code stays until the owner asks for a new one (the family asked for it to stay); the
 * guests' code changes by itself every 24 hours. Every session made with an old code stops at once.
 * A few wrong codes in a row lock the door for ten minutes.
 */
final class Access {
    private static final long DAY = 24 * 60 * 60_000L;
    /** Wrong codes per device (its address): eight lock that device for ten minutes, not the whole house. */
    private static final java.util.Map<String, int[]> fails = new java.util.HashMap<>();
    private static final java.util.Map<String, Long> lockedUntil = new java.util.HashMap<>();
    /** And for everyone together, a higher ceiling (many devices trying in turn): 40 in ten minutes. */
    private static int allFails;
    private static long allSince, allLockedUntil;

    private static SharedPreferences p(Context c) {
        return c.getApplicationContext().getSharedPreferences("phone", Context.MODE_PRIVATE);
    }

    /** The family's code: made once, then the same until the owner asks for a new one («رمز جديد»). */
    static synchronized String code(Context c) {
        String code = p(c).getString("code", null);
        if (code == null) code = newCode(c);
        return code;
    }

    static synchronized String newCode(Context c) {
        String code = String.format(java.util.Locale.US, "%06d", new SecureRandom().nextInt(1_000_000));
        // the guests' code goes with it: a new one is made the next time it is asked for
        p(c).edit().putString("code", code).putLong("codeAt", System.currentTimeMillis()).remove("guest")
                .remove("famSess").remove("guestSess").commit();
        return code;
    }

    /** The guests' code: it opens the games only, never the TV's controls. A new one every day, and with the family's. */
    static synchronized String guestCode(Context c) {
        code(c);
        SharedPreferences p = p(c);
        String g = p.getString("guest", null);
        long at = p.getLong("guestAt", 0);
        if (g == null || g.equals(p.getString("code", "")) || System.currentTimeMillis() - at > DAY) {
            g = String.format(java.util.Locale.US, "%06d", new SecureRandom().nextInt(1_000_000));
            p.edit().putString("guest", g).putLong("guestAt", System.currentTimeMillis()).remove("guestSess").commit();
        }
        return g;
    }

    static synchronized String guestSession(Context c, String key) {
        guestCode(c);   // a code that changed by itself takes its session with it
        return token(c, "guestSess");
    }

    /** When the guests' code changes by itself (the family's does not). */
    static synchronized long changesAt(Context c) {
        guestCode(c);
        return p(c).getLong("guestAt", 0) + DAY;
    }

    /**
     * The session the code gives: a part of the address that only someone who entered the code has. A random token
     * kept on the TV (not worked out from the code, so it cannot be guessed from the address and tried code by code);
     * a new family code makes a new one, and every phone enters the code again.
     */
    static synchronized String session(Context c, String key) {
        code(c);
        return token(c, "famSess");
    }

    private static String token(Context c, String name) {
        String t = p(c).getString(name, null);
        if (t == null) {
            byte[] b = new byte[16];
            new SecureRandom().nextBytes(b);
            StringBuilder h = new StringBuilder();
            for (byte x : b) h.append(String.format("%02x", x));
            t = h.toString();
            p(c).edit().putString(name, t).commit();
        }
        return t;
    }

    /** The session for this code, "no" when it is wrong, "locked" after too many wrong ones. */
    static String enter(Context c, String key, String typed, String ip) {
        return check(c, key, typed, ip);
    }

    /**
     * The bare address (192.168.x.x:8080, what the family types from memory): the guests' code gives the games, and
     * the family's code gives everything, as on the whole link. "no" or "locked" otherwise.
     */
    static String enterGuest(Context c, String key, String typed, String ip) {
        return check(c, key, typed, ip);
    }

    private static synchronized String check(Context c, String key, String typed, String ip) {
        long now = System.currentTimeMillis();
        if (now < allLockedUntil || now < lockedUntil.getOrDefault(ip, 0L)) return "locked";
        String t = typed.trim();
        if (t.equals(code(c))) {
            fails.remove(ip);
            return session(c, key);
        }
        if (t.equals(guestCode(c))) {
            // not a reset of the wrong tries: a guest could otherwise try the family's code without end
            return guestSession(c, key);
        }
        int[] f = fails.computeIfAbsent(ip, k -> new int[1]);
        if (++f[0] >= 8) {
            fails.remove(ip);
            lockedUntil.put(ip, now + 10 * 60_000L);
            return "locked";
        }
        if (now - allSince > 10 * 60_000L) {
            allSince = now;
            allFails = 0;
        }
        if (++allFails >= 40) {
            allLockedUntil = now + 10 * 60_000L;
            return "locked";
        }
        return "no";
    }

    private Access() {
    }
}
