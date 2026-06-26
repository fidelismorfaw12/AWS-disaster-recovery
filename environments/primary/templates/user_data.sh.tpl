#!/bin/bash
# User Data for App EC2 instances
# Installs a simple Node.js web app that connects to Aurora and S3.
# This is intentionally minimal - replace with your real app deployment.

set -euxo pipefail

# Wait for network
sleep 30

# Install dependencies
yum update -y
yum install -y nodejs npm git amazon-cloudwatch-agent

# Create app directory
mkdir -p /opt/app
cd /opt/app

# Write the app file
cat > /opt/app/server.js <<'APPEOF'
const http = require('http');
const os = require('os');
const AWS = require('aws-sdk');

const PORT = process.env.APP_PORT || 8080;
const REGION = process.env.APP_REGION || 'us-east-1';
const ENVIRONMENT = process.env.APP_ENVIRONMENT || 'unknown';
const DB_HOST = process.env.DB_HOST || 'localhost';
const DB_NAME = process.env.DB_NAME || 'appdb';
const S3_BUCKET = process.env.S3_BUCKET || '';

AWS.config.update({ region: REGION });
const s3 = new AWS.S3();

let requestCount = 0;

const server = http.createServer(async (req, res) => {
  requestCount++;

  if (req.url === '/health') {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      status: 'healthy',
      timestamp: new Date().toISOString(),
      hostname: os.hostname(),
      region: REGION,
      environment: ENVIRONMENT
    }));
    return;
  }

  if (req.url === '/') {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      message: 'Hello from AWS Disaster Recovery demo app',
      region: REGION,
      environment: ENVIRONMENT,
      hostname: os.hostname(),
      db_host: DB_HOST,
      db_name: DB_NAME,
      s3_bucket: S3_BUCKET,
      request_count: requestCount,
      timestamp: new Date().toISOString()
    }));
    return;
  }

  res.writeHead(404);
  res.end('Not Found');
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`App listening on port $${PORT} in region $${REGION} ($${ENVIRONMENT})`);
});
APPEOF

# Write package.json
cat > /opt/app/package.json <<'PKGEOF'
{
  "name": "dr-demo-app",
  "version": "1.0.0",
  "main": "server.js",
  "dependencies": {
    "aws-sdk": "^2.1500.0"
  }
}
PKGEOF

# Install dependencies
cd /opt/app && npm install --production

# Configure CloudWatch agent
cat > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json <<'CWEOF'
{
  "metrics": {
    "metrics_collected": {
      "mem": { "measurement": ["mem_used_percent"], "metrics_collection_interval": 60 },
      "disk": { "measurement": ["used_percent"], "metrics_collection_interval": 60, "resources": ["*"] }
    }
  },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          { "file_path": "/var/log/app.log", "log_group_name": "/aws/ec2/app", "log_stream_name": "{instance_id}" }
        ]
      }
    }
  }
}
CWEOF

systemctl enable amazon-cloudwatch-agent
systemctl start amazon-cloudwatch-agent

# Create systemd service for the app
cat > /etc/systemd/system/app.service <<'SVCEOF'
[Unit]
Description=DR Demo App
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/app
Environment=APP_PORT=${app_port}
Environment=APP_REGION=${region}
Environment=APP_ENVIRONMENT=${environment}
Environment=DB_HOST=${db_host}
Environment=DB_NAME=${db_name}
Environment=S3_BUCKET=${s3_bucket}
ExecStart=/usr/bin/node /opt/app/server.js
Restart=always
RestartSec=10
StandardOutput=append:/var/log/app.log
StandardError=append:/var/log/app.log

[Install]
WantedBy=multi-user.target
SVCEOF

systemctl daemon-reload
systemctl enable app
systemctl start app

echo "App deployment complete at $(date)" >> /var/log/app.log
