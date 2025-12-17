// services/ingest-gateway/src/server.js
const express = require('express');
const promClient = require('prom-client');
const axios = require('axios');
const { Pool } = require('pg');
const AWS = require('aws-sdk');

const app = express();
const PORT = process.env.PORT || 8080;

// Prometheus metrics
const register = new promClient.Registry();
promClient.collectDefaultMetrics({ register });

const ingestStreamsActive = new promClient.Gauge({
  name: 'ingest_streams_active',
  help: 'Number of active ingestion streams',
  registers: [register]
});

const ingestBytesReceived = new promClient.Counter({
  name: 'ingest_bytes_received_total',
  help: 'Total bytes received for ingestion',
  registers: [register]
});

const ingestErrorsTotal = new promClient.Counter({
  name: 'ingest_errors_total',
  help: 'Total ingestion errors',
  labelNames: ['error_type'],
  registers: [register]
});

const ingestDuration = new promClient.Histogram({
  name: 'ingest_processing_duration_seconds',
  help: 'Duration of ingestion processing',
  buckets: [0.1, 0.5, 1, 2, 5],
  registers: [register]
});

// Database connection
const pool = new Pool({
  host: process.env.DB_HOST || 'postgres',
  port: process.env.DB_PORT || 5432,
  user: process.env.DB_USER || 'streaming',
  password: process.env.DB_PASSWORD || 'password',
  database: process.env.DB_NAME || 'streaming_db',
  max: 20,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 2000,
});

// S3/MinIO configuration
const s3 = new AWS.S3({
  endpoint: process.env.S3_ENDPOINT || 'http://minio:9000',
  accessKeyId: process.env.S3_ACCESS_KEY || 'minioadmin',
  secretAccessKey: process.env.S3_SECRET_KEY || 'minioadmin',
  s3ForcePathStyle: true,
  signatureVersion: 'v4'
});

// In-memory stream tracking
let activeStreams = new Map();

app.use(express.json({ limit: '50mb' }));
app.use(express.raw({ type: 'video/*', limit: '100mb' }));

// Health check endpoints
app.get('/health/liveness', (req, res) => {
  res.json({ status: 'alive', timestamp: new Date().toISOString() });
});

app.get('/health/readiness', async (req, res) => {
  try {
    // Check database connection
    await pool.query('SELECT 1');
    
    // Check processor service connectivity
    const processorHealth = await axios.get(
      `http://${process.env.PROCESSOR_SERVICE || 'stream-processor.processor.svc.cluster.local:8081'}/health/liveness`,
      { timeout: 2000 }
    ).catch(() => ({ status: 503 }));
    
    if (processorHealth.status === 200) {
      res.json({ 
        status: 'ready', 
        database: 'connected',
        processor: 'connected',
        timestamp: new Date().toISOString() 
      });
    } else {
      throw new Error('Processor service unavailable');
    }
  } catch (error) {
    res.status(503).json({ 
      status: 'not ready', 
      error: error.message,
      timestamp: new Date().toISOString() 
    });
  }
});

// Metrics endpoint
app.get('/metrics', async (req, res) => {
  res.set('Content-Type', register.contentType);
  res.end(await register.metrics());
});

// Start stream ingestion
app.post('/api/v1/streams/start', async (req, res) => {
  const timer = ingestDuration.startTimer();
  
  try {
    const { streamId, metadata } = req.body;
    
    if (!streamId) {
      ingestErrorsTotal.inc({ error_type: 'validation' });
      return res.status(400).json({ error: 'streamId is required' });
    }
    
    // Store stream metadata in database
    const result = await pool.query(
      'INSERT INTO streams (stream_id, metadata, status, created_at) VALUES ($1, $2, $3, NOW()) RETURNING *',
      [streamId, JSON.stringify(metadata), 'active']
    );
    
    // Track active stream
    activeStreams.set(streamId, {
      startTime: Date.now(),
      bytesReceived: 0
    });
    
    ingestStreamsActive.set(activeStreams.size);
    
    // Notify processor service
    await axios.post(
      `http://${process.env.PROCESSOR_SERVICE || 'stream-processor.processor.svc.cluster.local:8081'}/api/v1/jobs/create`,
      {
        streamId,
        type: 'transcode',
        priority: metadata.priority || 'normal'
      }
    );
    
    timer();
    res.json({
      success: true,
      stream: result.rows[0],
      message: 'Stream ingestion started'
    });
    
  } catch (error) {
    timer();
    ingestErrorsTotal.inc({ error_type: 'server' });
    console.error('Stream start error:', error);
    res.status(500).json({ error: 'Failed to start stream' });
  }
});

// Receive stream data
app.post('/api/v1/streams/:streamId/data', async (req, res) => {
  try {
    const { streamId } = req.params;
    const streamData = req.body;
    
    if (!activeStreams.has(streamId)) {
      ingestErrorsTotal.inc({ error_type: 'invalid_stream' });
      return res.status(404).json({ error: 'Stream not found' });
    }
    
    const dataSize = Buffer.byteLength(streamData);
    ingestBytesReceived.inc(dataSize);
    
    // Update stream tracking
    const stream = activeStreams.get(streamId);
    stream.bytesReceived += dataSize;
    
    // Upload to object storage
    const s3Key = `streams/${streamId}/${Date.now()}.chunk`;
    await s3.putObject({
      Bucket: 'video-streams',
      Key: s3Key,
      Body: streamData,
      ContentType: 'video/mp4'
    }).promise();
    
    // Update database
    await pool.query(
      'UPDATE streams SET bytes_received = bytes_received + $1, updated_at = NOW() WHERE stream_id = $2',
      [dataSize, streamId]
    );
    
    res.json({ success: true, bytesReceived: stream.bytesReceived });
    
  } catch (error) {
    ingestErrorsTotal.inc({ error_type: 'upload' });
    console.error('Stream data error:', error);
    res.status(500).json({ error: 'Failed to process stream data' });
  }
});

// Stop stream
app.post('/api/v1/streams/:streamId/stop', async (req, res) => {
  try {
    const { streamId } = req.params;
    
    if (!activeStreams.has(streamId)) {
      return res.status(404).json({ error: 'Stream not found' });
    }
    
    // Update database
    await pool.query(
      'UPDATE streams SET status = $1, updated_at = NOW() WHERE stream_id = $2',
      ['stopped', streamId]
    );
    
    // Remove from tracking
    activeStreams.delete(streamId);
    ingestStreamsActive.set(activeStreams.size);
    
    res.json({ success: true, message: 'Stream stopped' });
    
  } catch (error) {
    ingestErrorsTotal.inc({ error_type: 'server' });
    console.error('Stream stop error:', error);
    res.status(500).json({ error: 'Failed to stop stream' });
  }
});

// Get stream status
app.get('/api/v1/streams/:streamId', async (req, res) => {
  try {
    const { streamId } = req.params;
    
    const result = await pool.query(
      'SELECT * FROM streams WHERE stream_id = $1',
      [streamId]
    );
    
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Stream not found' });
    }
    
    const stream = result.rows[0];
    const active = activeStreams.has(streamId);
    
    res.json({
      stream,
      active,
      stats: active ? activeStreams.get(streamId) : null
    });
    
  } catch (error) {
    console.error('Stream status error:', error);
    res.status(500).json({ error: 'Failed to get stream status' });
  }
});

// List all streams
app.get('/api/v1/streams', async (req, res) => {
  try {
    const result = await pool.query(
      'SELECT * FROM streams ORDER BY created_at DESC LIMIT 100'
    );
    
    res.json({
      streams: result.rows,
      activeCount: activeStreams.size
    });
    
  } catch (error) {
    console.error('Stream list error:', error);
    res.status(500).json({ error: 'Failed to list streams' });
  }
});

// Graceful shutdown
process.on('SIGTERM', async () => {
  console.log('SIGTERM received, shutting down gracefully');
  
  // Stop accepting new connections
  server.close(async () => {
    // Close database pool
    await pool.end();
    console.log('Server shutdown complete');
    process.exit(0);
  });
  
  // Force shutdown after 30 seconds
  setTimeout(() => {
    console.error('Forced shutdown after timeout');
    process.exit(1);
  }, 30000);
});

const server = app.listen(PORT, () => {
  console.log(`Ingest Gateway listening on port ${PORT}`);
  console.log(`Health checks: /health/liveness, /health/readiness`);
  console.log(`Metrics: /metrics`);
});