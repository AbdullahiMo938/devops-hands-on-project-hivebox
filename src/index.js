import cron from 'node-cron';
import express from "express";
import APP_VERSION from "./version.js";
import * as client from 'prom-client';
import 'dotenv/config';
import Redis from "ioredis";
import { S3Client, PutObjectCommand } from "@aws-sdk/client-s3";

// ==========================================
// 1. Express App
// ==========================================
const app = express();

// ==========================================
// 2. Redis / Valkey Client
// ==========================================
const valkey = new Redis({
  host: process.env.REDIS_HOST || "localhost",
  port: process.env.REDIS_PORT || 6379,
  connectTimeout: 5000,
  maxRetriesPerRequest: 5,

  retryStrategy(times) {
    return Math.min(times * 50, 2000);
  }
});

valkey.on("connect", () => {
  console.log("✅ Connected to Valkey/Redis");
});

valkey.on("error", (err) => {
  console.error("❌ Valkey Error:", err.message);
});

// ==========================================
// 3. S3 / MinIO Client
// ==========================================
// Settings come from the environment, never from the code:
// - Local MinIO: set S3_ENDPOINT plus AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY
//   in .env (see .env.example).
// - Real AWS: leave S3_ENDPOINT unset and the SDK finds short-lived
//   credentials itself (e.g. an IAM role on EKS), so no keys are stored.
const s3 = new S3Client({
  region: process.env.AWS_REGION || "us-east-1",
  ...(process.env.S3_ENDPOINT && {
    endpoint: process.env.S3_ENDPOINT,
    forcePathStyle: true, // Necessary for MinIO
  }),
});

// ==========================================
// 4. Prometheus Metrics
// ==========================================
const register = new client.Registry();

client.collectDefaultMetrics({
  register
});

const tempGauge = new client.Gauge({
  name: "hivebox_global_avg_temp_24h",
  help: "Average temperature from all active global sensors in the last 24 hours",
  registers: [register]
});

const archiveCounter = new client.Counter({
  name: "hivebox_archive_total",
  help: "Count of archive operations",
  labelNames: ["result"], // "success" or "failure"
  registers: [register]
});

// Request rate, errors and latency for every endpoint (the "RED" metrics).
const httpDuration = new client.Histogram({
  name: "hivebox_http_request_duration_seconds",
  help: "Duration of HTTP requests in seconds",
  labelNames: ["method", "route", "status_code"],
  buckets: [0.01, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10],
  registers: [register]
});

app.use((req, res, next) => {
  const end = httpDuration.startTimer();
  res.on("finish", () => {
    // Use the matched route (e.g. "/temperature"), not the raw URL, so random
    // paths can't create unlimited label values.
    const route = req.route ? req.route.path : "unmatched";
    end({ method: req.method, route, status_code: res.statusCode });
  });
  next();
});

// ==========================================
// 5. Fetch Global Temperature Data
// ==========================================
async function getGlobalAverage() {
  try {
    // 24 hour window
    const timeWindow = new Date(
      Date.now() - 24 * 60 * 60 * 1000
    ).toISOString();

    // IMPORTANT:
    // Removed minimal=true because it removes useful fields
    const url =
      `https://api.opensensemap.org/boxes?phenomenon=temperature&date=${timeWindow}`;

    console.log(`🌐 Fetching global data since: ${timeWindow}`);

    const resp = await fetch(url);

    if (!resp.ok) {
      throw new Error(`API Error: ${resp.status}`);
    }

    const boxes = await resp.json();

    console.log(`📦 Boxes fetched: ${boxes.length}`);

    // Extract temperatures safely
    const temperatures = boxes
      .flatMap(box => box.sensors || [])
      .map(sensor => {
        const value = sensor?.lastMeasurement?.value;
        return parseFloat(value);
      })
      .filter(temp => {
        return !isNaN(temp) && temp > -50 && temp < 60;
      });

    console.log(`🌡️ Valid temperatures: ${temperatures.length}`);

    if (temperatures.length === 0) {
      return {
        averageTemp: 0,
        sensorsCount: 0,
        status: "No valid measurements"
      };
    }

    // Calculate average
    const averageTemp =
      temperatures.reduce((sum, temp) => sum + temp, 0) /
      temperatures.length;

    return {
      averageTemp: parseFloat(averageTemp.toFixed(2)),
      sensorsCount: temperatures.length,

      status:
        averageTemp < 10
          ? "Too cold"
          : averageTemp <= 36
          ? "Good"
          : "Too Hot",

      window: "Last 24 hours",
      timestamp: new Date().toISOString()
    };

  } catch (err) {
    console.error("❌ Global Fetch Error:", err.message);
    return null;
  }
}

// ==========================================
// 6. Archive to S3 / MinIO
// ==========================================
async function archiveToStorage() {
  try {
    const data = await valkey.get("latest_temp");

    if (!data) {
      return {
        status: "empty"
      };
    }

    const fileName = `archive-24h-${Date.now()}.json`;

    await s3.send(
      new PutObjectCommand({
        Bucket: process.env.S3_BUCKET || "hiveboxbucket",
        Key: fileName,
        Body: data,
        ContentType: "application/json"
      })
    );

    console.log(`📁 Archived: ${fileName}`);
    archiveCounter.inc({ result: "success" });

    return {
      status: "success",
      file: fileName
    };

  } catch (error) {
    // Count failures too, so a Grafana panel / alert can show them.
    archiveCounter.inc({ result: "failure" });
    console.error("❌ S3 Archive Failed:", error.message);

    return {
      status: "error",
      error: error.message
    };
  }
}

// ==========================================
// 7. Routes
// ==========================================

// Health / Version Route
app.get("/version", (req, res) => {
  res.send(`HiveBox API running. Version: ${APP_VERSION}`);
});

// Temperature Route
app.get("/temperature", async (req, res) => {
  const result = await getGlobalAverage();

  if (!result) {
    return res.status(503).json({
      error: "Service unavailable"
    });
  }

  // Cache result
  if (result.sensorsCount > 0) {
    try {
      await valkey.set(
        "latest_temp",
        JSON.stringify(result),
        "EX",
        3600
      );

      tempGauge.set(result.averageTemp);

    } catch (err) {
      console.error("❌ Cache update failed:", err.message);
    }
  }

  res.json(result);
});

// Readiness Route: Kubernetes only sends traffic to a pod that can reach Valkey
app.get("/readyz", async (req, res) => {
  try {
    await valkey.ping();
    res.status(200).send("OK");
  } catch (err) {
    console.error("❌ Readiness check failed:", err.message);
    res.status(503).send("Service Unavailable");
  }
});

// Prometheus Metrics Route
app.get("/metrics", async (req, res) => {
  res.setHeader("Content-Type", register.contentType);
  res.end(await register.metrics());
});

// Manual Archive Route
app.get("/store", async (req, res) => {
  const result = await archiveToStorage();

  res.json({
    message: "Manual archive triggered",
    details: result
  });
});

// ==========================================
// 8. Cron Job
// ==========================================

// Every 5 minutes
const archiveJob = cron.schedule("*/5 * * * *", async () => {
  console.log("⏰ Running scheduled archive...");
  await archiveToStorage();
});

// ==========================================
// 9. Export App
// ==========================================
// The server is started in server.js, not here: starting it in both places
// made the second listen() fail with EADDRINUSE, and tests can import the
// app without opening a port.
export default app;
export { archiveJob, valkey };