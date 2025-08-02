-- ================================================
-- SMARTSQL ROUTE ADVISOR - COMPLETE DATABASE SETUP
-- PostgreSQL with PostGIS Extension
-- ================================================

-- Enable PostGIS extension for geospatial operations
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS postgis_topology;

-- ================================================
-- PHASE 1: CREATE CORE TABLES
-- ================================================

-- 1.1 Cities Table
DROP TABLE IF EXISTS cities CASCADE;
CREATE TABLE cities (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE,
    code VARCHAR(20) NOT NULL UNIQUE,
    center_lat DECIMAL(10, 8) NOT NULL,
    center_lng DECIMAL(11, 8) NOT NULL,
    bounds_ne_lat DECIMAL(10, 8) NOT NULL,
    bounds_ne_lng DECIMAL(11, 8) NOT NULL,
    bounds_sw_lat DECIMAL(10, 8) NOT NULL,
    bounds_sw_lng DECIMAL(11, 8) NOT NULL,
    population INTEGER,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 1.2 Road Segments Table
DROP TABLE IF EXISTS road_segments CASCADE;
CREATE TABLE road_segments (
    id SERIAL PRIMARY KEY,
    city_id INTEGER REFERENCES cities(id) ON DELETE CASCADE,
    segment_name VARCHAR(200) NOT NULL,
    road_type VARCHAR(50) NOT NULL, -- highway, arterial, local, etc.
    start_lat DECIMAL(10, 8) NOT NULL,
    start_lng DECIMAL(11, 8) NOT NULL,
    end_lat DECIMAL(10, 8) NOT NULL,
    end_lng DECIMAL(11, 8) NOT NULL,
    length_km DECIMAL(8, 3) NOT NULL,
    max_speed INTEGER NOT NULL, -- km/h
    lanes INTEGER DEFAULT 2,
    toll_road BOOLEAN DEFAULT FALSE,
    geometry GEOMETRY(LINESTRING, 4326), -- PostGIS geometry
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 1.3 Traffic Data Table (Real-time updates)
DROP TABLE IF EXISTS traffic_data CASCADE;
CREATE TABLE traffic_data (
    id SERIAL PRIMARY KEY,
    segment_id INTEGER REFERENCES road_segments(id) ON DELETE CASCADE,
    current_speed INTEGER NOT NULL, -- km/h
    congestion_level VARCHAR(20) NOT NULL CHECK (congestion_level IN ('free', 'moderate', 'heavy', 'blocked')),
    delay_minutes INTEGER DEFAULT 0,
    confidence_score DECIMAL(3, 2) DEFAULT 0.95, -- 0.0 to 1.0
    data_source VARCHAR(50) DEFAULT 'tomtom_api',
    recorded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX (segment_id, recorded_at DESC)
);

-- 1.4 User Queries Table (Analytics)
DROP TABLE IF EXISTS user_queries CASCADE;
CREATE TABLE user_queries (
    id SERIAL PRIMARY KEY,
    session_id VARCHAR(100),
    city_id INTEGER REFERENCES cities(id),
    start_lat DECIMAL(10, 8) NOT NULL,
    start_lng DECIMAL(11, 8) NOT NULL,
    end_lat DECIMAL(10, 8) NOT NULL,
    end_lng DECIMAL(11, 8) NOT NULL,
    start_address TEXT,
    end_address TEXT,
    query_time TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    ip_address INET,
    user_agent TEXT
);

-- 1.5 Routes Table (Calculated routes)
DROP TABLE IF EXISTS routes CASCADE;
CREATE TABLE routes (
    id SERIAL PRIMARY KEY,
    query_id INTEGER REFERENCES user_queries(id) ON DELETE CASCADE,
    route_segments INTEGER[] NOT NULL, -- Array of segment IDs
    total_distance_km DECIMAL(8, 3) NOT NULL,
    estimated_time_minutes INTEGER NOT NULL,
    actual_time_minutes INTEGER, -- if user provides feedback
    route_quality_score DECIMAL(3, 2), -- 0.0 to 1.0
    alternative_rank INTEGER DEFAULT 1, -- 1=best, 2=second best, etc.
    route_geometry GEOMETRY(LINESTRING, 4326),
    calculated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 1.6 Traffic Anomalies Table (Optional Advanced Feature)
DROP TABLE IF EXISTS traffic_anomalies CASCADE;
CREATE TABLE traffic_anomalies (
    id SERIAL PRIMARY KEY,
    segment_id INTEGER REFERENCES road_segments(id),
    anomaly_type VARCHAR(50) NOT NULL, -- accident, construction, event, weather
    severity VARCHAR(20) NOT NULL CHECK (severity IN ('low', 'medium', 'high', 'critical')),
    description TEXT,
    start_time TIMESTAMP NOT NULL,
    end_time TIMESTAMP,
    impact_radius_km DECIMAL(5, 2) DEFAULT 1.0,
    reported_by VARCHAR(50) DEFAULT 'system',
    verified BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- ================================================
-- PHASE 2: INSERT SAMPLE DATA
-- ================================================

-- 2.1 Insert Cities
INSERT INTO cities (name, code, center_lat, center_lng, bounds_ne_lat, bounds_ne_lng, bounds_sw_lat, bounds_sw_lng, population) VALUES
('Hyderabad', 'hyderabad', 17.3850, 78.4867, 17.6000, 78.8000, 17.2000, 78.2000, 10000000),
('Bangalore', 'bangalore', 12.9716, 77.5946, 13.2000, 77.9000, 12.7000, 77.3000, 12000000),
('Chennai', 'chennai', 13.0827, 80.2707, 13.4000, 80.6000, 12.8000, 79.9000, 11000000);

-- 2.2 Insert Road Segments for Hyderabad
INSERT INTO road_segments (city_id, segment_name, road_type, start_lat, start_lng, end_lat, end_lng, length_km, max_speed, lanes, toll_road) VALUES
(1, 'Outer Ring Road - Gachibowli to Kondapur', 'highway', 17.4240, 78.3480, 17.4584, 78.3631, 8.5, 80, 6, TRUE),
(1, 'HITEC City Main Road', 'arterial', 17.4584, 78.3631, 17.4481, 78.3811, 2.1, 60, 4, FALSE),
(1, 'Banjara Hills Road No. 1', 'arterial', 17.4139, 78.4480, 17.4284, 78.4267, 3.2, 50, 4, FALSE),
(1, 'Jubilee Hills Check Post', 'local', 17.4284, 78.4267, 17.4481, 78.3811, 4.8, 40, 2, FALSE),
(1, 'Cyberabad Expressway', 'highway', 17.4481, 78.3811, 17.3850, 78.4867, 12.3, 100, 8, TRUE),
(1, 'Tank Bund Road', 'arterial', 17.4126, 78.4799, 17.4294, 78.4748, 2.5, 50, 4, FALSE),
(1, 'Secunderabad - Hyderabad Highway', 'highway', 17.4399, 78.4983, 17.3850, 78.4867, 15.2, 80, 6, FALSE);

-- 2.3 Insert Road Segments for Bangalore
INSERT INTO road_segments (city_id, segment_name, road_type, start_lat, start_lng, end_lat, end_lng, length_km, max_speed, lanes, toll_road) VALUES
(2, 'Outer Ring Road - Electronic City', 'highway', 12.8450, 77.6600, 12.9716, 77.5946, 18.5, 80, 6, TRUE),
(2, 'Whitefield - Mahadevapura Road', 'arterial', 12.9698, 77.7499, 12.9716, 77.5946, 16.2, 60, 4, FALSE),
(2, 'Koramangala - Indiranagar Link', 'arterial', 12.9279, 77.6271, 12.9716, 77.5946, 8.1, 40, 4, FALSE),
(2, 'MG Road - Brigade Road', 'local', 12.9716, 77.5946, 12.9750, 77.6050, 1.2, 30, 2, FALSE),
(2, 'Airport Road - Hebbal Flyover', 'highway', 13.0358, 77.5970, 12.9716, 77.5946, 12.8, 80, 6, FALSE);

-- 2.4 Insert Road Segments for Chennai
INSERT INTO road_segments (city_id, segment_name, road_type, start_lat, start_lng, end_lat, end_lng, length_km, max_speed, lanes, toll_road) VALUES
(3, 'OMR (Old Mahabalipuram Road)', 'highway', 13.0827, 80.2707, 12.7820, 80.2282, 35.5, 80, 6, FALSE),
(3, 'Anna Salai (Mount Road)', 'arterial', 13.0878, 80.2785, 13.0827, 80.2707, 5.2, 40, 4, FALSE),
(3, 'ECR (East Coast Road)', 'highway', 13.0827, 80.2707, 12.6186, 80.3207, 52.3, 80, 4, FALSE),
(3, 'GST Road', 'arterial', 13.0827, 80.2707, 12.9165, 80.1408, 22.1, 60, 4, FALSE),
(3, 'Poonamallee High Road', 'arterial', 13.0827, 80.2707, 13.1067, 80.0969, 18.7, 50, 4, FALSE);

-- 2.5 Generate PostGIS Geometry for road segments
UPDATE road_segments 
SET geometry = ST_GeomFromText(
    'LINESTRING(' || start_lng || ' ' || start_lat || ', ' || end_lng || ' ' || end_lat || ')', 
    4326
);

-- 2.6 Insert Initial Traffic Data (simulate real-time data)
INSERT INTO traffic_data (segment_id, current_speed, congestion_level, delay_minutes, confidence_score, data_source) 
SELECT 
    id,
    CASE 
        WHEN RANDOM() < 0.4 THEN max_speed * 0.9  -- Free flow
        WHEN RANDOM() < 0.7 THEN max_speed * 0.6  -- Moderate
        ELSE max_speed * 0.3                      -- Heavy traffic
    END as current_speed,
    CASE 
        WHEN RANDOM() < 0.4 THEN 'free'
        WHEN RANDOM() < 0.7 THEN 'moderate'
        ELSE 'heavy'
    END as congestion_level,
    FLOOR(RANDOM() * 20) as delay_minutes,
    0.85 + (RANDOM() * 0.15) as confidence_score,
    'simulation'
FROM road_segments;

-- ================================================
-- PHASE 3: CREATE INDEXES FOR PERFORMANCE
-- ================================================

-- Spatial indexes for PostGIS
CREATE INDEX idx_road_segments_geometry ON road_segments USING GIST (geometry);
CREATE INDEX idx_road_segments_start_point ON road_segments USING BTREE (start_lat, start_lng);
CREATE INDEX idx_road_segments_end_point ON road_segments USING BTREE (end_lat, end_lng);

-- Performance indexes
CREATE INDEX idx_traffic_data_segment_time ON traffic_data (segment_id, recorded_at DESC);
CREATE INDEX idx_user_queries_city_time ON user_queries (city_id, query_time DESC);
CREATE INDEX idx_routes_query_rank ON routes (query_id, alternative_rank);

-- ================================================
-- PHASE 4: CORE SQL FUNCTIONS FOR ROUTING
-- ================================================

-- 4.1 Function to find nearest road segment to a point
CREATE OR REPLACE FUNCTION find_nearest_segment(
    input_lat DECIMAL, 
    input_lng DECIMAL, 
    city_code VARCHAR
) RETURNS TABLE(
    segment_id INTEGER,
    segment_name VARCHAR,
    distance_km DECIMAL
) AS $$
BEGIN
    RETURN QUERY
    SELECT 
        rs.id,
        rs.segment_name,
        ST_Distance(
            ST_GeomFromText('POINT(' || input_lng || ' ' || input_lat || ')', 4326)::geography,
            rs.geometry::geography
        ) / 1000 as distance_km
    FROM road_segments rs
    JOIN cities c ON rs.city_id = c.id
    WHERE c.code = city_code
    ORDER BY ST_Distance(
        ST_GeomFromText('POINT(' || input_lng || ' ' || input_lat || ')', 4326),
        rs.geometry
    )
    LIMIT 5;
END;
$$ LANGUAGE plpgsql;

-- 4.2 Function to calculate route with traffic data
CREATE OR REPLACE FUNCTION calculate_optimal_route(
    start_lat DECIMAL,
    start_lng DECIMAL,
    end_lat DECIMAL,
    end_lng DECIMAL,
    city_code VARCHAR
) RETURNS TABLE(
    route_segments INTEGER[],
    total_distance DECIMAL,
    estimated_time INTEGER,
    route_quality DECIMAL
) AS $$
DECLARE
    start_segment INTEGER;
    end_segment INTEGER;
    city_id INTEGER;
BEGIN
    -- Get city ID
    SELECT id INTO city_id FROM cities WHERE code = city_code;
    
    -- Find nearest segments to start and end points
    SELECT segment_id INTO start_segment 
    FROM find_nearest_segment(start_lat, start_lng, city_code) 
    LIMIT 1;
    
    SELECT segment_id INTO end_segment 
    FROM find_nearest_segment(end_lat, end_lng, city_code) 
    LIMIT 1;
    
    -- Simplified route calculation (in production, use pgRouting)
    RETURN QUERY
    WITH route_calc AS (
        SELECT 
            ARRAY[start_segment, end_segment] as segments,
            SUM(rs.length_km) as total_dist,
            SUM(
                CASE 
                    WHEN td.current_speed > 0 THEN (rs.length_km / td.current_speed) * 60
                    ELSE (rs.length_km / rs.max_speed) * 60
                END
            ) as total_time,
            AVG(td.confidence_score) as quality
        FROM road_segments rs
        LEFT JOIN traffic_data td ON rs.id = td.segment_id 
            AND td.recorded_at = (
                SELECT MAX(recorded_at) 
                FROM traffic_data 
                WHERE segment_id = rs.id
            )
        WHERE rs.id IN (start_segment, end_segment)
    )
    SELECT 
        segments,
        total_dist,
        total_time::INTEGER,
        quality
    FROM route_calc;
END;
$$ LANGUAGE plpgsql;

-- 4.3 Function to update traffic data (for real-time updates)
CREATE OR REPLACE FUNCTION update_traffic_data(
    segment_id INTEGER,
    new_speed INTEGER,
    new_congestion VARCHAR,
    new_delay INTEGER DEFAULT 0
) RETURNS BOOLEAN AS $$
BEGIN
    INSERT INTO traffic_data (segment_id, current_speed, congestion_level, delay_minutes)
    VALUES (segment_id, new_speed, new_congestion, new_delay);
    
    RETURN TRUE;
EXCEPTION WHEN OTHERS THEN
    RETURN FALSE;
END;
$$ LANGUAGE plpgsql;

-- ================================================
-- PHASE 5: ANALYTICS & REPORTING VIEWS
-- ================================================

-- 5.1 Traffic Summary View
CREATE OR REPLACE VIEW v_traffic_summary AS
SELECT 
    c.name as city_name,
    rs.segment_name,
    rs.road_type,
    td.congestion_level,
    td.current_speed,
    rs.max_speed,
    ROUND(((rs.max_speed - td.current_speed)::DECIMAL / rs.max_speed) * 100, 2) as speed_reduction_pct,
    td.delay_minutes,
    td.recorded_at
FROM road_segments rs
JOIN cities c ON rs.city_id = c.id
JOIN traffic_data td ON rs.id = td.segment_id
WHERE td.recorded_at = (
    SELECT MAX(recorded_at) 
    FROM traffic_data 
    WHERE segment_id = rs.id
);

-- 5.2 Route Analytics View
CREATE OR REPLACE VIEW v_route_analytics AS
SELECT 
    c.name as city_name,
    DATE(uq.query_time) as query_date,
    COUNT(*) as total_queries,
    AVG(r.total_distance_km) as avg_distance,
    AVG(r.estimated_time_minutes) as avg_time,
    AVG(r.route_quality_score) as avg_quality
FROM user_queries uq
JOIN cities c ON uq.city_id = c.id
LEFT JOIN routes r ON uq.id = r.query_id
GROUP BY c.name, DATE(uq.query_time)
ORDER BY query_date DESC;

-- 5.3 Peak Traffic Hours View
CREATE OR REPLACE VIEW v_peak_traffic AS
SELECT 
    EXTRACT(HOUR FROM recorded_at) as hour_of_day,
    AVG(CASE WHEN congestion_level = 'heavy' THEN 1 ELSE 0 END) * 100 as heavy_traffic_pct,
    COUNT(*) as total_readings
FROM traffic_data
WHERE recorded_at >= CURRENT_DATE - INTERVAL '7 days'
GROUP BY EXTRACT(HOUR FROM recorded_at)
ORDER BY hour_of_day;

-- ================================================
-- PHASE 6: STORED PROCEDURES FOR API ENDPOINTS
-- ================================================

-- 6.1 Get City Information
CREATE OR REPLACE FUNCTION api_get_cities()
RETURNS JSON AS $$
BEGIN
    RETURN (
        SELECT json_agg(
            json_build_object(
                'id', id,
                'name', name,
                'code', code,
                'center', json_build_object('lat', center_lat, 'lng', center_lng),
                'bounds', json_build_object(
                    'ne', json_build_object('lat', bounds_ne_lat, 'lng', bounds_ne_lng),
                    'sw', json_build_object('lat', bounds_sw_lat, 'lng', bounds_sw_lng)
                )
            )
        )
        FROM cities
    );
END;
$$ LANGUAGE plpgsql;

-- 6.2 Get Road Segments for a City
CREATE OR REPLACE FUNCTION api_get_segments(city_code VARCHAR)
RETURNS JSON AS $$
BEGIN
    RETURN (
        SELECT json_agg(
            json_build_object(
                'id', rs.id,
                'name', rs.segment_name,
                'type', rs.road_type,
                'coordinates', json_build_array(
                    json_build_array(rs.start_lat, rs.start_lng),
                    json_build_array(rs.end_lat, rs.end_lng)
                ),
                'maxSpeed', rs.max_speed,
                'currentSpeed', COALESCE(td.current_speed, rs.max_speed),
                'trafficStatus', COALESCE(td.congestion_level, 'free'),
                'delay', COALESCE(td.delay_minutes, 0)
            )
        )
        FROM road_segments rs
        JOIN cities c ON rs.city_id = c.id
        LEFT JOIN traffic_data td ON rs.id = td.segment_id 
            AND td.recorded_at = (
                SELECT MAX(recorded_at) 
                FROM traffic_data 
                WHERE segment_id = rs.id
            )
        WHERE c.code = city_code
    );
END;
$$ LANGUAGE plpgsql;

-- ================================================
-- PHASE 7: SAMPLE DATA GENERATION & TESTING
-- ================================================

-- Insert sample user queries for testing
DO $$
DECLARE
    i INTEGER;
    city_ids INTEGER[] := ARRAY[1, 2, 3];
    random_city INTEGER;
BEGIN
    FOR i IN 1..100 LOOP
        random_city := city_ids[1 + floor(random() * 3)];
        
        INSERT INTO user_queries (
            session_id,
            city_id,
            start_lat,
            start_lng,
            end_lat,
            end_lng,
            start_address,
            end_address,
            query_time
        ) VALUES (
            'session_' || i,
            random_city,
            17.3 + (random() * 0.4),
            78.2 + (random() * 0.6),
            17.3 + (random() * 0.4),
            78.2 + (random() * 0.6),
            'Sample Start Address ' || i,
            'Sample End Address ' || i,
            CURRENT_TIMESTAMP - (random() * INTERVAL '30 days')
        );
    END LOOP;
END $$;

-- ================================================
-- PHASE 8: DATABASE MAINTENANCE & OPTIMIZATION
-- ================================================

-- Auto-cleanup old traffic data (keep last 24 hours)
CREATE OR REPLACE FUNCTION cleanup_old_traffic_data()
RETURNS INTEGER AS $$
DECLARE
    deleted_count INTEGER;
BEGIN
    DELETE FROM traffic_data 
    WHERE recorded_at < CURRENT_TIMESTAMP - INTERVAL '24 hours';
    
    GET DIAGNOSTICS deleted_count = ROW_COUNT;
    RETURN deleted_count;
END;
$$ LANGUAGE plpgsql;

-- Schedule cleanup job (requires pg_cron extension)
-- SELECT cron.schedule('cleanup-traffic', '0 */6 * * *', 'SELECT cleanup_old_traffic_data();');

-- ================================================
-- VERIFICATION QUERIES
-- ================================================

-- Test the setup
SELECT 'Database setup completed successfully!' as status;
SELECT COUNT(*) as cities_count FROM cities;
SELECT COUNT(*) as segments_count FROM road_segments;
SELECT COUNT(*) as traffic_records FROM traffic_data;

-- Test spatial queries
SELECT * FROM find_nearest_segment(17.4240, 78.3480, 'hyderabad');

-- Test route calculation
SELECT * FROM calculate_optimal_route(17.4240, 78.3480, 17.3850, 78.4867, 'hyderabad');