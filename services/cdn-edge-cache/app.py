# services/cdn-edge-cache/app.py
from flask import Flask, request, jsonify, send_file
from prometheus_client import Counter, Histogram, Gauge, generate_latest
from functools import lru_cache
import os
import time
import psycopg2
from psycopg2.pool import SimpleConnectionPool
import boto3
from botocore.exceptions import ClientError
import logging
import signal
import sys

app = Flask(__name__)

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# Prometheus metrics
cache_hits = Counter('cdn_cache_hits_total', 'Total number of cache hits')
cache_misses = Counter('cdn_cache_misses_total', 'Total number of cache misses')
requests_total = Counter('cdn_requests_total', 'Total number of requests', ['method', 'endpoint'])
request_duration = Histogram('cdn_request_duration_seconds', 'Request duration')
errors_total = Counter('cdn_errors_total', 'Total errors', ['error_type'])
active_connections = Gauge('cdn_active_connections', 'Number of active connections')

# Database connection pool
db_pool = None

def init_db_pool():
    global db_pool
    try:
        db_pool = SimpleConnectionPool(
            minconn=1,
            maxconn=20,
            host=os.getenv('DB_HOST', 'postgres'),
            port=os.getenv('DB_PORT', '5432'),
            user=os.getenv('DB_USER', 'streaming'),
            password=os.getenv('DB_PASSWORD', 'password'),
            database=os.getenv('DB_NAME', 'streaming_db')
        )
        logger.info("Database connection pool initialized")
    except Exception as e:
        logger.error(f"Failed to initialize database pool: {e}")
        raise

# S3/MinIO client
s3_client = boto3.client(
    's3',
    endpoint_url=os.getenv('S3_ENDPOINT', 'http://minio:9000'),
    aws_access_key_id=os.getenv('S3_ACCESS_KEY', 'minioadmin'),
    aws_secret_access_key=os.getenv('S3_SECRET_KEY', 'minioadmin'),
    config=boto3.session.Config(signature_version='s3v4')
)

# In-memory cache
content_cache = {}

@lru_cache(maxsize=1000)
def get_cached_content(key):
    """LRU cache for content"""
    return content_cache.get(key)

@app.before_request
def before_request():
    request.start_time = time.time()
    active_connections.inc()
    requests_total.labels(method=request.method, endpoint=request.endpoint or 'unknown').inc()

@app.after_request
def after_request(response):
    duration = time.time() - request.start_time
    request_duration.observe(duration)
    active_connections.dec()
    return response

@app.route('/health/liveness', methods=['GET'])
def health_liveness():
    """Liveness probe - checks if service is running"""
    return jsonify({
        'status': 'alive',
        'timestamp': time.time()
    }), 200

@app.route('/health/readiness', methods=['GET'])
def health_readiness():
    """Readiness probe - checks if service is ready to serve traffic"""
    try:
        # Check database connection
        conn = db_pool.getconn()
        cursor = conn.cursor()
        cursor.execute('SELECT 1')
        cursor.close()
        db_pool.putconn(conn)
        
        # Check S3 connectivity
        try:
            s3_client.list_buckets()
            s3_status = 'connected'
        except Exception as e:
            s3_status = 'disconnected'
            logger.warning(f"S3 connectivity check failed: {e}")
        
        return jsonify({
            'status': 'ready',
            'database': 'connected',
            's3': s3_status,
            'cache_size': len(content_cache),
            'timestamp': time.time()
        }), 200
        
    except Exception as e:
        logger.error(f"Readiness check failed: {e}")
        errors_total.labels(error_type='readiness').inc()
        return jsonify({
            'status': 'not ready',
            'error': str(e),
            'timestamp': time.time()
        }), 503

@app.route('/metrics', methods=['GET'])
def metrics():
    """Prometheus metrics endpoint"""
    return generate_latest(), 200, {'Content-Type': 'text/plain; charset=utf-8'}

@app.route('/api/v1/content/<stream_id>', methods=['GET'])
def get_content(stream_id):
    """Serve content with caching"""
    try:
        # Check cache first
        cached = get_cached_content(stream_id)
        if cached:
            cache_hits.inc()
            logger.info(f"Cache hit for stream {stream_id}")
            return jsonify({
                'stream_id': stream_id,
                'url': cached['url'],
                'metadata': cached['metadata'],
                'cached': True
            }), 200
        
        cache_misses.inc()
        logger.info(f"Cache miss for stream {stream_id}")
        
        # Get from database
        conn = db_pool.getconn()
        try:
            cursor = conn.cursor()
            cursor.execute(
                'SELECT stream_id, metadata, status FROM streams WHERE stream_id = %s',
                (stream_id,)
            )
            result = cursor.fetchone()
            cursor.close()
            
            if not result:
                return jsonify({'error': 'Stream not found'}), 404
            
            stream_id_db, metadata, status = result
            
            # Generate S3 URL
            try:
                url = s3_client.generate_presigned_url(
                    'get_object',
                    Params={
                        'Bucket': 'video-streams',
                        'Key': f'streams/{stream_id}/output.m3u8'
                    },
                    ExpiresIn=3600
                )
            except ClientError as e:
                logger.error(f"Failed to generate S3 URL: {e}")
                errors_total.labels(error_type='s3').inc()
                url = f'/static/streams/{stream_id}'
            
            # Cache the result
            content_cache[stream_id] = {
                'url': url,
                'metadata': metadata,
                'timestamp': time.time()
            }
            
            return jsonify({
                'stream_id': stream_id,
                'url': url,
                'metadata': metadata,
                'status': status,
                'cached': False
            }), 200
            
        finally:
            db_pool.putconn(conn)
            
    except Exception as e:
        logger.error(f"Error serving content: {e}")
        errors_total.labels(error_type='server').inc()
        return jsonify({'error': 'Internal server error'}), 500

@app.route('/api/v1/content/<stream_id>/segments/<segment>', methods=['GET'])
def get_segment(stream_id, segment):
    """Serve video segments"""
    try:
        # Check cache
        cache_key = f"{stream_id}:{segment}"
        if cache_key in content_cache:
            cache_hits.inc()
            return send_file(
                content_cache[cache_key],
                mimetype='video/mp2t'
            )
        
        cache_misses.inc()
        
        # Fetch from S3
        try:
            response = s3_client.get_object(
                Bucket='video-streams',
                Key=f'streams/{stream_id}/{segment}'
            )
            
            content = response['Body'].read()
            
            # Cache the segment
            content_cache[cache_key] = content
            
            return content, 200, {'Content-Type': 'video/mp2t'}
            
        except ClientError as e:
            logger.error(f"S3 error: {e}")
            errors_total.labels(error_type='s3').inc()
            return jsonify({'error': 'Segment not found'}), 404
            
    except Exception as e:
        logger.error(f"Error serving segment: {e}")
        errors_total.labels(error_type='server').inc()
        return jsonify({'error': 'Internal server error'}), 500

@app.route('/api/v1/streams', methods=['GET'])
def list_streams():
    """List available streams"""
    try:
        conn = db_pool.getconn()
        try:
            cursor = conn.cursor()
            cursor.execute(
                'SELECT stream_id, status, created_at FROM streams ORDER BY created_at DESC LIMIT 50'
            )
            results = cursor.fetchall()
            cursor.close()
            
            streams = [
                {
                    'stream_id': row[0],
                    'status': row[1],
                    'created_at': row[2].isoformat() if row[2] else None
                }
                for row in results
            ]
            
            return jsonify({
                'streams': streams,
                'total': len(streams)
            }), 200
            
        finally:
            db_pool.putconn(conn)
            
    except Exception as e:
        logger.error(f"Error listing streams: {e}")
        errors_total.labels(error_type='server').inc()
        return jsonify({'error': 'Internal server error'}), 500

@app.route('/api/v1/cache/clear', methods=['POST'])
def clear_cache():
    """Clear the content cache"""
    try:
        content_cache.clear()
        get_cached_content.cache_clear()
        
        return jsonify({
            'success': True,
            'message': 'Cache cleared'
        }), 200
        
    except Exception as e:
        logger.error(f"Error clearing cache: {e}")
        return jsonify({'error': 'Failed to clear cache'}), 500

@app.route('/api/v1/cache/stats', methods=['GET'])
def cache_stats():
    """Get cache statistics"""
    try:
        return jsonify({
            'cache_size': len(content_cache),
            'cache_info': get_cached_content.cache_info()._asdict()
        }), 200
        
    except Exception as e:
        logger.error(f"Error getting cache stats: {e}")
        return jsonify({'error': 'Failed to get cache stats'}), 500

def cleanup():
    """Cleanup resources on shutdown"""
    logger.info("Cleaning up resources...")
    if db_pool:
        db_pool.closeall()
    logger.info("Cleanup complete")

def signal_handler(sig, frame):
    """Handle shutdown signals"""
    logger.info(f"Received signal {sig}, shutting down...")
    cleanup()
    sys.exit(0)

if __name__ == '__main__':
    # Register signal handlers
    signal.signal(signal.SIGTERM, signal_handler)
    signal.signal(signal.SIGINT, signal_handler)
    
    # Initialize database pool
    init_db_pool()
    
    # Start the server
    port = int(os.getenv('PORT', 8082))
    logger.info(f"Starting CDN Edge Cache on port {port}")
    
    app.run(
        host='0.0.0.0',
        port=port,
        debug=False,
        threaded=True
    )