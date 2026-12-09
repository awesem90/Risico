package com.godot.game;

import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.app.Notification;
import android.os.Build;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;

/**
 * Risico: a background check, about every fifteen minutes, for online games
 * waiting on this player. It asks the same Supabase function the menu uses
 * ("risico_my_games") with the player's token, which the game writes to
 * user://notify.json, and posts one notification per game and turn.
 */
public class TurnCheck extends JobService {
	static final int JOB_ID = 7301;
	static final String CHANNEL = "turns";
	static volatile boolean foreground = false;

	public static void schedule(Context ctx) {
		JobScheduler js = (JobScheduler) ctx.getSystemService(Context.JOB_SCHEDULER_SERVICE);
		if (js == null) {
			return;
		}
		for (JobInfo j : js.getAllPendingJobs()) {
			if (j.getId() == JOB_ID) {
				return;
			}
		}
		JobInfo job = new JobInfo.Builder(JOB_ID, new ComponentName(ctx, TurnCheck.class))
				.setPeriodic(15 * 60 * 1000L)
				.setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
				.setPersisted(true)
				.build();
		js.schedule(job);
	}

	public static boolean hasConfig(Context ctx) {
		return new File(ctx.getFilesDir(), "notify.json").exists();
	}

	@Override
	public boolean onStartJob(final JobParameters params) {
		new Thread(() -> {
			try {
				check(TurnCheck.this);
			} catch (Exception e) {
				Log.w("TurnCheck", "check failed", e);
			}
			jobFinished(params, false);
		}).start();
		return true;
	}

	@Override
	public boolean onStopJob(JobParameters params) {
		return true;
	}

	static void check(Context ctx) throws Exception {
		File f = new File(ctx.getFilesDir(), "notify.json");
		if (!f.exists()) {
			return;
		}
		JSONObject cfg = new JSONObject(read(new FileInputStream(f)));
		if (!cfg.optBoolean("on", true)) {
			return;
		}
		HttpURLConnection c = (HttpURLConnection) new URL(cfg.getString("url") + "/rest/v1/rpc/risico_my_games").openConnection();
		c.setConnectTimeout(15000);
		c.setReadTimeout(15000);
		c.setRequestMethod("POST");
		c.setDoOutput(true);
		c.setRequestProperty("apikey", cfg.getString("key"));
		c.setRequestProperty("Content-Type", "application/json");
		JSONObject body = new JSONObject();
		body.put("p_token", cfg.getString("token"));
		try (OutputStream out = c.getOutputStream()) {
			out.write(body.toString().getBytes(StandardCharsets.UTF_8));
		}
		int status = c.getResponseCode();
		if (status != 200) {
			Log.w("TurnCheck", "server said " + status);
			return;
		}
		JSONArray games = new JSONArray(read(c.getInputStream()));
		Log.i("TurnCheck", "games: " + games.length() + ", app in front: " + foreground);
		SharedPreferences seen = ctx.getSharedPreferences("turns", Context.MODE_PRIVATE);
		SharedPreferences.Editor edit = seen.edit();
		for (int i = 0; i < games.length(); i++) {
			JSONObject g = games.getJSONObject(i);
			String code = g.optString("code");
			String key = waitingKey(g);
			if (key == null) {
				edit.remove(code);
				continue;
			}
			if (key.equals(seen.getString(code, ""))) {
				continue;
			}
			// While the game is open you can see it is your move; the reminder
			// waits until you leave the app with the turn still to play.
			if (foreground) {
				continue;
			}
			edit.putString(code, key);
			notify(ctx, code, i, "setup".equals(g.optString("phase"))
					? "Place your opening armies in game " + code + "."
					: "It's your turn in game " + code + ". You have a week to move.");
		}
		edit.apply();
	}

	/** A key for the turn this game is waiting on us for, or null when it is not. */
	static String waitingKey(JSONObject g) {
		if (!"playing".equals(g.optString("status")) || g.isNull("winner") || g.optInt("winner") != -1) {
			return null;
		}
		if ("setup".equals(g.optString("phase"))) {
			return !g.isNull("setup_left") && g.optInt("setup_left") > 0 ? "setup" : null;
		}
		if (g.optInt("current", -1) != g.optInt("seat", -2)) {
			return null;
		}
		return "turn" + g.optString("turn_id");
	}

	static void notify(Context ctx, String code, int n, String text) {
		NotificationManager nm = (NotificationManager) ctx.getSystemService(Context.NOTIFICATION_SERVICE);
		if (nm == null) {
			return;
		}
		Notification.Builder b;
		if (Build.VERSION.SDK_INT >= 26) {
			nm.createNotificationChannel(new NotificationChannel(CHANNEL, "Your turn", NotificationManager.IMPORTANCE_DEFAULT));
			b = new Notification.Builder(ctx, CHANNEL);
		} else {
			b = new Notification.Builder(ctx);
		}
		Intent open = new Intent(ctx, GodotApp.class);
		open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
		int flags = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 23 ? PendingIntent.FLAG_IMMUTABLE : 0);
		b.setSmallIcon(R.drawable.notify_icon)
				.setContentTitle("Risico: your move")
				.setContentText(text)
				.setAutoCancel(true)
				.setContentIntent(PendingIntent.getActivity(ctx, 0, open, flags));
		nm.notify(1000 + Math.abs(code.hashCode() % 100000), b.build());
	}

	static String read(InputStream in) throws Exception {
		try (InputStream s = in) {
			ByteArrayOutputStream out = new ByteArrayOutputStream();
			byte[] buf = new byte[8192];
			int r;
			while ((r = s.read(buf)) > 0) {
				out.write(buf, 0, r);
			}
			return out.toString("UTF-8");
		}
	}
}
