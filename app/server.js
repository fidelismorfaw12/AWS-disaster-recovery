/**
 * Sample web application for the AWS Disaster Recovery demo.
 *
 * This is a minimal Express-like HTTP server that:
 *   - Serves a /health endpoint (used by ALB health checks and Route 53)
 *   - Serves a / endpoint with environment info (for visual verification of failover)
 *   - Serves a /metadata endpoint with region info
 *
 * In a real deployment, you would replace this with your actual application
 * (Rails, Django, Express, Spring Boot, etc.).
 *
 * The important parts for DR are:
 *   1. /health endpoint returns 200 when the app is healthy
 *   2. The app reads DB connection info from environment variables
 *   3. The app can survive a DB connection blip during Aurora promotion
 */

const http = require('http');
const os = require('os');
const { EC2MetadataService } = require('aws-sdk/clients/ec2');

const PORT = process.env.APP_PORT || 8080;
const REGION = process.env.APP_REGION || process.env.AWS_REGION || 'unknown';
const ENVIRONMENT = process.env.APP_ENVIRONMENT || 'unknown';
const DB_HOST = process.env.DB_HOST || 'localhost';
const DB_NAME = process.env.DB_NAME || 'appdb';
const S3_BUCKET = process.env.S3_BUCKET || '';

let requestCount = 0;
let startTime = Date.now();

const server = http.createServer((req, res) => {
  requestCount++;

  // CORS headers for browser-based testing
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }

  if (req.url === '/health') {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      status: 'healthy',
      timestamp: new Date().toISOString(),
      uptime_seconds: Math.floor((Date.now() - startTime) / 1000),
      hostname: os.hostname(),
      region: REGION,
      environment: ENVIRONMENT
    }));
    return;
  }

  if (req.url === '/' || req.url === '/index.html') {
    const html = renderHomePage();
    res.writeHead(200, { 'Content-Type': 'text/html' });
    res.end(html);
    return;
  }

  if (req.url === '/metadata') {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      message: 'AWS Disaster Recovery Demo',
      region: REGION,
      environment: ENVIRONMENT,
      hostname: os.hostname(),
      db_host: DB_HOST,
      db_name: DB_NAME,
      s3_bucket: S3_BUCKET,
      request_count: requestCount,
      uptime_seconds: Math.floor((Date.now() - startTime) / 1000),
      node_version: process.version,
      timestamp: new Date().toISOString()
    }, null, 2));
    return;
  }

  if (req.url === '/stress') {
    // Simulate CPU load for testing autoscaling
    const start = Date.now();
    while (Date.now() - start < 1000) {
      Math.sqrt(Math.random() * 1000000);
    }
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ message: 'Stressed CPU for 1 second' }));
    return;
  }

  res.writeHead(404, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify({ error: 'Not Found', path: req.url }));
});

function renderHomePage() {
  const regionColor = REGION.includes('us-east') ? '#FF9900' : '#232F3E';
  const envColor = ENVIRONMENT === 'primary' ? '#0F8A0F' : '#A04000';

  return `<!DOCTYPE html>
<html>
<head>
  <title>AWS DR Demo - ${ENVIRONMENT}</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; margin: 40px; background: #f5f5f5; }
    .container { max-width: 800px; margin: 0 auto; background: white; padding: 40px; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
    h1 { color: #232F3E; margin-top: 0; }
    .badge { display: inline-block; padding: 4px 12px; border-radius: 12px; color: white; font-weight: bold; margin-right: 8px; }
    .region { background: ${regionColor}; }
    .env { background: ${envColor}; }
    .info { background: #f9f9f9; padding: 20px; border-radius: 4px; margin: 20px 0; font-family: monospace; }
    .info div { margin: 5px 0; }
    .label { color: #666; display: inline-block; width: 200px; }
    .value { color: #232F3E; font-weight: bold; }
    a { color: #FF9900; }
  </style>
</head>
<body>
  <div class="container">
    <h1>AWS Disaster Recovery Demo</h1>
    <div>
      <span class="badge region">${REGION}</span>
      <span class="badge env">${ENVIRONMENT}</span>
    </div>
    <div class="info">
      <div><span class="label">Hostname:</span> <span class="value">${os.hostname()}</span></div>
      <div><span class="label">Region:</span> <span class="value">${REGION}</span></div>
      <div><span class="label">Environment:</span> <span class="value">${ENVIRONMENT}</span></div>
      <div><span class="label">Database Host:</span> <span class="value">${DB_HOST}</span></div>
      <div><span class="label">Database Name:</span> <span class="value">${DB_NAME}</span></div>
      <div><span class="label">S3 Bucket:</span> <span class="value">${S3_BUCKET}</span></div>
      <div><span class="label">Request Count:</span> <span class="value">${requestCount}</span></div>
      <div><span class="label">Uptime:</span> <span class="value">${Math.floor((Date.now() - startTime) / 1000)}s</span></div>
      <div><span class="label">Timestamp:</span> <span class="value">${new Date().toISOString()}</span></div>
    </div>
    <p>If you're seeing this page with the <strong>${REGION}</strong> badge, you know which region is serving your traffic right now.</p>
    <p>Endpoints:</p>
    <ul>
      <li><a href="/health">/health</a> - Health check (used by ALB & Route 53)</li>
      <li><a href="/metadata">/metadata</a> - JSON metadata</li>
      <li><a href="/stress">/stress</a> - CPU stress test (for autoscaling)</li>
    </ul>
  </div>
</body>
</html>`;
}

server.listen(PORT, '0.0.0.0', () => {
  console.log(`[${ENVIRONMENT}] App listening on port ${PORT} in region ${REGION}`);
  console.log(`  DB Host: ${DB_HOST}`);
  console.log(`  S3 Bucket: ${S3_BUCKET}`);
});

// Graceful shutdown
process.on('SIGTERM', () => {
  console.log('SIGTERM received, shutting down gracefully');
  server.close(() => process.exit(0));
});

process.on('SIGINT', () => {
  console.log('SIGINT received, shutting down gracefully');
  server.close(() => process.exit(0));
});

// Handle uncaught errors so the process doesn't crash on a bad request
process.on('uncaughtException', (err) => {
  console.error('Uncaught exception:', err);
});

process.on('unhandledRejection', (err) => {
  console.error('Unhandled rejection:', err);
});
