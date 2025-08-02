# ================================================
# SMARTSQL ROUTE ADVISOR - FASTAPI BACKEND
# Main backend server with database integration
# ================================================

from fastapi import FastAPI, HTTPException, BackgroundTasks, Depends
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, validator
from typing import List, Optional, Dict, Any
import asyncpg
import json
import logging
import os
from datetime import datetime, timedelta
import asyncio
from contextlib import asynccontextmanager
import httpx
from dataclasses import dataclass

# ================================================
# CONFIGURATION & SETUP
# ================================================

# Environment variables (use python-dotenv in production)
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://user:password@localhost:5432/smartsql_routes")
TOMTOM_API_KEY = os.getenv("TOMTOM_API_KEY", "your_tomtom_api_key_here")
REDIS_URL = os.getenv("REDIS_URL", "redis://localhost:6379")

# Logging setup
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# ================================================
# PYDANTIC MODELS
# ================================================

class LocationModel(BaseModel):
    lat: float
    lng: float
    
    @validator('lat')
    def validate_latitude(cls, v):
        if not -90 <= v <= 90:
            raise ValueError('Latitude must be between -90 and 90')
        return v
    
    @validator('lng')
    def validate_longitude(cls, v):
        if not -180 <= v <= 180:
            raise ValueError('Longitude must be between -180 and 180')
        return v

class RouteRequest(BaseModel):
    start: LocationModel
    end: LocationModel
    city_code: str
    avoid_tolls: bool = False
    avoid_highways: bool = False
    session_id: Optional[str] = None

class TrafficUpdate(BaseModel):
    segment_id: int
    current_speed: int
    congestion_level: str
    delay_minutes: int = 0
    confidence_score: float = 0.95

class RouteResponse(BaseModel):
    route_id: str
    segments: List[Dict[str, Any]]
    total_distance_km: float
    estimated_time_minutes: int
    route_quality_score: float
    traffic_warnings: List[str]
    alternative_routes: List[Dict[str, Any]]

# ================================================
# DATABASE CONNECTION POOL
# ================================================

class DatabaseManager:
    def __init__(self):
        self.pool = None
        
    async def create_pool(self):
        """Create connection pool"""
        try:
            self.pool = await asyncpg.create_pool(
                DATABASE_URL,
                min_size=5,
                max_size=20,
                command_timeout=60
            )
            logger.info("Database connection pool created successfully")
        except Exception as e:
            logger.error(f"Failed to create database pool: {e}")
            raise
    
    async def close_pool(self):
        """Close connection pool"""
        if self.pool:
            await self.pool.close()
            logger.info("Database connection pool closed")
    
    async def get_connection(self):
        """Get database connection from pool"""
        if not self.pool:
            await self.create_pool()
        return self.pool.acquire()

# Global database manager instance
db_manager = DatabaseManager()

# ================================================
# TRAFFIC DATA SERVICE
# ================================================

class TrafficService:
    def __init__(self):
        self.tomtom_base_url = "https://api.tomtom.com/traffic/services/4"
        self.api_key = TOMTOM_API_KEY
        
    async def fetch_traffic_flow(self, lat: float, lng: float, zoom: int = 12) -> Dict:
        """Fetch real-time traffic data from TomTom API"""
        if not self.api_key or self.api_key == "your_tomtom_api_key_here":
            # Return simulated data if no API key
            return self._simulate_traffic_data(lat, lng)
        
        url = f"{self.tomtom_base_url}/flowSegmentData/absolute/10/json"
        params = {
            "key": self.api_key,
            "point": f"{lat},{lng}",
            "format": "json"
        }
        
        try:
            async with httpx.AsyncClient() as client:
                response = await client.get(url, params=params, timeout=10.0)
                response.raise_for_status()
                return response.json()
        except Exception as e:
            logger.warning(f"TomTom API error: {e}, falling back to simulation")
            return self._simulate_traffic_data(lat, lng)
    
    def _simulate_traffic_data(self, lat: float, lng: float) -> Dict:
        """Generate simulated traffic data"""
        import random
        current_hour = datetime.now().hour
        
        # Simulate rush hour traffic
        if 7 <= current_hour <= 10 or 17 <= current_hour <= 20:
            congestion_multiplier = 0.4  # Heavy traffic during rush hours
        elif 10 <= current_hour <= 17:
            congestion_multiplier = 0.7  # Moderate traffic during day
        else:
            congestion_multiplier = 0.9  # Light traffic at night
        
        base_speed = random.randint(40, 80)
        current_speed = int(base_speed * congestion_multiplier)
        
        if current_speed >= base_speed * 0.8:
            congestion_level = "free"
        elif current_speed >= base_speed * 0.5:
            congestion_level = "moderate"
        else:
            congestion_level = "heavy"
        
        return {
            "flowSegmentData": {
                "currentSpeed": current_speed,
                "freeFlowSpeed": base_speed,
                "confidence": random.uniform(0.8, 0.98),
                "coordinates": {"lat": lat, "lng": lng}
            },
            "congestion_level": congestion_level,
            "delay_minutes": max(0, int((base_speed - current_speed) / 10))
        }

# Global traffic service instance
traffic_service = TrafficService()

# ================================================
# FASTAPI APP INITIALIZATION
# ================================================

@asynccontextmanager
async def lifespan(app: FastAPI):
    # Startup
    logger.info("Starting SmartSQL Route Advisor API...")
    await db_manager.create_pool()
    
    # Start background tasks
    asyncio.create_task(traffic_data_updater())
    
    yield
    
    # Shutdown
    logger.info("Shutting down SmartSQL Route Advisor API...")
    await db_manager.close_pool()

app = FastAPI(
    title="SmartSQL Route Advisor API",
    description="Intelligent route planning with real-time traffic analysis",
    version="1.0.0",
    lifespan=lifespan
)

# CORS middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # Configure properly for production
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ================================================
# API ENDPOINTS
# ================================================

@app.get("/")
async def root():
    """Health check endpoint"""
    return {
        "message": "SmartSQL Route Advisor API",
        "version": "1.0.0",
        "status": "running",
        "timestamp": datetime.now().isoformat()
    }

@app.get("/api/cities")
async def get_cities():
    """Get all available cities"""
    try:
        async with db_manager.get_connection() as conn:
            result = await conn.fetchval("SELECT api_get_cities()")
            return JSONResponse(content=json.loads(result))
    except Exception as e:
        logger.error(f"Error fetching cities: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch cities")

@app.get("/api/segments/{city_code}")
async def get_segments(city_code: str):
    """Get road segments for a specific city"""
    try:
        async with db_manager.get_connection() as conn:
            result = await conn.fetchval("SELECT api_get_segments($1)", city_code)
            if not result:
                raise HTTPException(status_code=404, detail=f"City '{city_code}' not found")
            return JSONResponse(content=json.loads(result))
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Error fetching segments for {city_code}: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch road segments")

@app.post("/api/route/calculate")
async def calculate_route(request: RouteRequest, background_tasks: BackgroundTasks):
    """Calculate optimal route between two points"""
    try:
        # Log user query
        background_tasks.add_task(log_user_query, request)
        
        async with db_manager.get_connection() as conn:
            # Calculate route using SQL function
            route_result = await conn.fetchrow(
                "SELECT * FROM calculate_optimal_route($1, $2, $3, $4, $5)",
                request.start.lat, request.start.lng,
                request.end.lat, request.end.lng,
                request.city_code
            )
            
            if not route_result:
                raise HTTPException(status_code=404, detail="No route found")
            
            # Get detailed segment information
            segment_ids = route_result['route_segments']
            segments_data = await get_segments_details(conn, segment_ids)
            
            # Generate traffic warnings
            warnings = generate_traffic_warnings(segments_data)
            
            # Create route response
            route_id = f"route_{datetime.now().strftime('%Y%m%d_%H%M%S')}_{hash(str(request.start) + str(request.end)) % 10000}"
            
            response = RouteResponse(
                route_id=route_id,
                segments=segments_data,
                total_distance_km=float(route_result['total_distance']),
                estimated_time_minutes=int(route_result['estimated_time']),
                route_quality_score=float(route_result['route_quality'] or 0.8),
                traffic_warnings=warnings,
                alternative_routes=[]  # Could be expanded for multiple route options
            )
            
            # Store calculated route
            background_tasks.add_task(store_calculated_route, route_result, request, route_id)
            
            return response
            
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Error calculating route: {e}")
        raise HTTPException(status_code=500, detail="Failed to calculate route")

@app.get("/api/traffic/{segment_id}")
async def get_traffic_data(segment_id: int):
    """Get current traffic data for a specific road segment"""
    try:
        async with db_manager.get_connection() as conn:
            traffic_data = await conn.fetchrow("""
                SELECT 
                    td.current_speed,
                    td.congestion_level,
                    td.delay_minutes,
                    td.confidence_score,
                    td.recorded_at,
                    rs.segment_name,
                    rs.max_speed
                FROM traffic_data td
                JOIN road_segments rs ON td.segment_id = rs.id
                WHERE td.segment_id = $1
                ORDER BY td.recorded_at DESC
                LIMIT 1
            """, segment_id)
            
            if not traffic_data:
                raise HTTPException(status_code=404, detail="Traffic data not found")
            
            return {
                "segment_id": segment_id,
                "segment_name": traffic_data['segment_name'],
                "current_speed": traffic_data['current_speed'],
                "max_speed": traffic_data['max_speed'],
                "congestion_level": traffic_data['congestion_level'],
                "delay_minutes": traffic_data['delay_minutes'],
                "confidence_score": traffic_data['confidence_score'],
                "last_updated": traffic_data['recorded_at'].isoformat()
            }
            
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Error fetching traffic data for segment {segment_id}: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch traffic data")

@app.post("/api/traffic/update")
async def update_traffic_data(updates: List[TrafficUpdate]):
    """Update traffic data for multiple segments (admin endpoint)"""
    try:
        async with db_manager.get_connection() as conn:
            updated_count = 0
            for update in updates:
                result = await conn.fetchval(
                    "SELECT update_traffic_data($1, $2, $3, $4)",
                    update.segment_id,
                    update.current_speed,
                    update.congestion_level,
                    update.delay_minutes
                )
                if result:
                    updated_count += 1
            
            return {
                "message": f"Updated traffic data for {updated_count} segments",
                "updated_count": updated_count,
                "total_requested": len(updates)
            }
            
    except Exception as e:
        logger.error(f"Error updating traffic data: {e}")
        raise HTTPException(status_code=500, detail="Failed to update traffic data")

@app.get("/api/analytics/traffic-summary")
async def get_traffic_summary():
    """Get traffic summary analytics"""
    try:
        async with db_manager.get_connection() as conn:
            summary = await conn.fetch("""
                SELECT * FROM v_traffic_summary 
                ORDER BY city_name, speed_reduction_pct DESC 
                LIMIT 50
            """)
            
            return [dict(row) for row in summary]
            
    except Exception as e:
        logger.error(f"Error fetching traffic summary: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch traffic summary")

@app.get("/api/analytics/route-stats")
async def get_route_analytics():
    """Get route usage analytics"""
    try:
        async with db_manager.get_connection() as conn:
            stats = await conn.fetch("""
                SELECT * FROM v_route_analytics 
                ORDER BY query_date DESC 
                LIMIT 30
            """)
            
            return [dict(row) for row in stats]
            
    except Exception as e:
        logger.error(f"Error fetching route analytics: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch route analytics")

@app.get("/api/analytics/peak-hours")
async def get_peak_traffic_hours():
    """Get peak traffic hours analysis"""
    try:
        async with db_manager.get_connection() as conn:
            peak_hours = await conn.fetch("SELECT * FROM v_peak_traffic ORDER BY hour_of_day")
            
            return [dict(row) for row in peak_hours]
            
    except Exception as e:
        logger.error(f"Error fetching peak hours data: {e}")
        raise HTTPException(status_code=500, detail="Failed to fetch peak hours data")

# ================================================
# HELPER FUNCTIONS
# ================================================

async def get_segments_details(conn, segment_ids: List[int]) -> List[Dict[str, Any]]:
    """Get detailed information for route segments"""
    if not segment_ids:
        return []
    
    segments = await conn.fetch("""
        SELECT 
            rs.id,
            rs.segment_name,
            rs.road_type,
            rs.start_lat,
            rs.start_lng,
            rs.end_lat,
            rs.end_lng,
            rs.length_km,
            rs.max_speed,
            rs.lanes,
            rs.toll_road,
            td.current_speed,
            td.congestion_level,
            td.delay_minutes,
            td.confidence_score
        FROM road_segments rs
        LEFT JOIN traffic_data td ON rs.id = td.segment_id 
            AND td.recorded_at = (
                SELECT MAX(recorded_at) 
                FROM traffic_data 
                WHERE segment_id = rs.id
            )
        WHERE rs.id = ANY($1)
        ORDER BY array_position($1, rs.id)
    """, segment_ids)
    
    return [
        {
            "id": seg['id'],
            "name": seg['segment_name'],
            "type": seg['road_type'],
            "coordinates": [
                [seg['start_lat'], seg['start_lng']],
                [seg['end_lat'], seg['end_lng']]
            ],
            "length_km": float(seg['length_km']),
            "max_speed": seg['max_speed'],
            "current_speed": seg['current_speed'] or seg['max_speed'],
            "congestion_level": seg['congestion_level'] or 'free',
            "delay_minutes": seg['delay_minutes'] or 0,
            "confidence_score": float(seg['confidence_score'] or 0.85),
            "lanes": seg['lanes'],
            "toll_road": seg['toll_road']
        }
        for seg in segments
    ]

def generate_traffic_warnings(segments_data: List[Dict[str, Any]]) -> List[str]:
    """Generate traffic warnings based on segment conditions"""
    warnings = []
    
    for segment in segments_data:
        if segment['congestion_level'] == 'heavy':
            warnings.append(f"Heavy traffic on {segment['name']} - expect {segment['delay_minutes']} min delay")
        elif segment['congestion_level'] == 'blocked':
            warnings.append(f"Road closure on {segment['name']} - find alternative route")
        elif segment['toll_road']:
            warnings.append(f"Toll road: {segment['name']}")
    
    # Add general warnings
    total_delay = sum(seg['delay_minutes'] for seg in segments_data)
    if total_delay > 15:
        warnings.insert(0, f"Total expected delay: {total_delay} minutes")
    
    return warnings

async def log_user_query(request: RouteRequest):
    """Log user query for analytics"""
    try:
        async with db_manager.get_connection() as conn:
            await conn.execute("""
                INSERT INTO user_queries (
                    session_id, start_lat, start_lng, end_lat, end_lng,
                    start_address, end_address, query_time
                ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
            """, 
                request.session_id or f"anon_{datetime.now().strftime('%Y%m%d_%H%M%S')}",
                request.start.lat, request.start.lng,
                request.end.lat, request.end.lng,
                f"GPS: {request.start.lat}, {request.start.lng}",
                f"GPS: {request.end.lat}, {request.end.lng}",
                datetime.now()
            )
    except Exception as e:
        logger.error(f"Error logging user query: {e}")

async def store_calculated_route(route_result, request: RouteRequest, route_id: str):
    """Store calculated route for future reference"""
    try:
        async with db_manager.get_connection() as conn:
            # First get the query ID (latest for this session)
            query_id = await conn.fetchval("""
                SELECT id FROM user_queries 
                WHERE session_id = $1 
                ORDER BY query_time DESC 
                LIMIT 1
            """, request.session_id or f"anon_{datetime.now().strftime('%Y%m%d_%H%M%S')}")
            
            if query_id:
                await conn.execute("""
                    INSERT INTO routes (
                        query_id, route_segments, total_distance_km, 
                        estimated_time_minutes, route_quality_score, calculated_at
                    ) VALUES ($1, $2, $3, $4, $5, $6)
                """,
                    query_id,
                    route_result['route_segments'],
                    route_result['total_distance'],
                    route_result['estimated_time'],
                    route_result['route_quality'],
                    datetime.now()
                )
    except Exception as e:
        logger.error(f"Error storing calculated route: {e}")

# ================================================
# BACKGROUND TASKS
# ================================================

async def traffic_data_updater():
    """Background task to update traffic data every 10 minutes"""
    while True:
        try:
            logger.info("Starting traffic data update cycle...")
            
            async with db_manager.get_connection() as conn:
                # Get all road segments that need traffic updates
                segments = await conn.fetch("""
                    SELECT id, start_lat, start_lng, end_lat, end_lng, city_id
                    FROM road_segments
                    WHERE id NOT IN (
                        SELECT segment_id FROM traffic_data 
                        WHERE recorded_at > NOW() - INTERVAL '10 minutes'
                    )
                    LIMIT 50
                """)
                
                for segment in segments:
                    # Get traffic data for segment midpoint
                    mid_lat = (segment['start_lat'] + segment['end_lat']) / 2
                    mid_lng = (segment['start_lng'] + segment['end_lng']) / 2
                    
                    traffic_data = await traffic_service.fetch_traffic_flow(mid_lat, mid_lng)
                    
                    # Update database
                    if 'flowSegmentData' in traffic_data:
                        flow_data = traffic_data['flowSegmentData']
                        await conn.execute("""
                            INSERT INTO traffic_data (
                                segment_id, current_speed, congestion_level, 
                                delay_minutes, confidence_score, data_source
                            ) VALUES ($1, $2, $3, $4, $5, $6)
                        """,
                            segment['id'],
                            flow_data['currentSpeed'],
                            traffic_data['congestion_level'],
                            traffic_data['delay_minutes'],
                            flow_data['confidence'],
                            'tomtom_api'
                        )
                
                logger.info(f"Updated traffic data for {len(segments)} segments")
                
        except Exception as e:
            logger.error(f"Error in traffic data updater: {e}")
        
        # Wait 10 minutes before next update
        await asyncio.sleep(600)

async def cleanup_old_data():
    """Background task to cleanup old data every 6 hours"""
    while True:
        try:
            await asyncio.sleep(21600)  # 6 hours
            
            async with db_manager.get_connection() as conn:
                deleted = await conn.fetchval("SELECT cleanup_old_traffic_data()")
                logger.info(f"Cleaned up {deleted} old traffic records")
                
        except Exception as e:
            logger.error(f"Error in cleanup task: {e}")

# ================================================
# ERROR HANDLERS
# ================================================

@app.exception_handler(HTTPException)
async def http_exception_handler(request, exc):
    return JSONResponse(
        status_code=exc.status_code,
        content={
            "error": exc.detail,
            "timestamp": datetime.now().isoformat(),
            "path": str(request.url)
        }
    )

@app.exception_handler(Exception)
async def general_exception_handler(request, exc):
    logger.error(f"Unhandled exception: {exc}")
    return JSONResponse(
        status_code=500,
        content={
            "error": "Internal server error",
            "timestamp": datetime.now().isoformat(),
            "path": str(request.url)
        }
    )

# ================================================
# MAIN ENTRY POINT
# ================================================

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(
        "main:app",
        host="0.0.0.0",
        port=8000,
        reload=True,
        log_level="info"
    )
        