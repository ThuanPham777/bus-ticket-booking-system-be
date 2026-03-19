-- ============================================================
-- V1: Initial Schema — Bus Ticket Booking System
-- ============================================================

-- Enable UUID Extension
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ============================================================
-- Auto-update updated_at Trigger Function
-- ============================================================
CREATE OR REPLACE FUNCTION fn_update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- ============================================================
-- 1. Authentication & Authorization (RBAC)
-- ============================================================

-- 1.1 users
CREATE TABLE users (
    id            UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    email         VARCHAR(255) NOT NULL UNIQUE,
    password_hash VARCHAR(255),
    full_name     VARCHAR(100) NOT NULL,
    phone         VARCHAR(20),
    avatar_url    VARCHAR(500),
    is_verified   BOOLEAN      NOT NULL DEFAULT FALSE,
    is_active     BOOLEAN      NOT NULL DEFAULT TRUE,
    provider      VARCHAR(50)  NOT NULL DEFAULT 'local',
    provider_id   VARCHAR(255),
    last_login_at TIMESTAMPTZ,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    deleted_at    TIMESTAMPTZ
);

CREATE INDEX IX_users_email  ON users (email);
CREATE INDEX IX_users_phone  ON users (phone);
CREATE INDEX IX_users_active ON users (id) WHERE deleted_at IS NULL;

CREATE TRIGGER trg_users_updated_at
    BEFORE UPDATE ON users
    FOR EACH ROW EXECUTE FUNCTION fn_update_updated_at();

-- 1.2 roles
CREATE TABLE roles (
    id          UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    name        VARCHAR(50)  NOT NULL UNIQUE,
    description VARCHAR(255),
    is_active   BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- 1.3 permissions
CREATE TABLE permissions (
    id          UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    action      VARCHAR(50)  NOT NULL,
    resource    VARCHAR(50)  NOT NULL,
    description VARCHAR(255),
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    UNIQUE (action, resource)
);

-- 1.4 role_permissions
CREATE TABLE role_permissions (
    role_id       UUID        NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    permission_id UUID        NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (role_id, permission_id)
);

-- 1.5 user_roles
CREATE TABLE user_roles (
    user_id     UUID        NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role_id     UUID        NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    assigned_by UUID        REFERENCES users(id) ON DELETE SET NULL,
    PRIMARY KEY (user_id, role_id)
);

-- 1.6 refresh_tokens
CREATE TABLE refresh_tokens (
    id          UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     UUID         NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token       VARCHAR(500) NOT NULL UNIQUE,
    expires_at  TIMESTAMPTZ  NOT NULL,
    is_revoked  BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    device_info VARCHAR(255),
    ip_address  VARCHAR(50)
);

CREATE INDEX IX_refresh_tokens_user_id ON refresh_tokens (user_id);
CREATE INDEX IX_refresh_tokens_token   ON refresh_tokens (token);

-- ============================================================
-- 2. Routes & Stations
-- ============================================================

-- 2.1 stations
CREATE TABLE stations (
    id        UUID           PRIMARY KEY DEFAULT gen_random_uuid(),
    name      VARCHAR(200)   NOT NULL,
    address   VARCHAR(500),
    city      VARCHAR(100)   NOT NULL,
    latitude  DECIMAL(10,8),
    longitude DECIMAL(11,8),
    is_active BOOLEAN        NOT NULL DEFAULT TRUE
);

CREATE INDEX IX_stations_city ON stations (city);

-- 2.2 routes
CREATE TABLE routes (
    id                     UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    origin_station_id      UUID          NOT NULL REFERENCES stations(id) ON DELETE RESTRICT,
    destination_station_id UUID          NOT NULL REFERENCES stations(id) ON DELETE RESTRICT,
    distance_km            DECIMAL(10,2),
    duration_mins          INT,
    is_active              BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at             TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at             TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_routes_diff_stations CHECK (origin_station_id != destination_station_id)
);

CREATE INDEX IX_routes_origin_destination ON routes (origin_station_id, destination_station_id);

CREATE TRIGGER trg_routes_updated_at
    BEFORE UPDATE ON routes
    FOR EACH ROW EXECUTE FUNCTION fn_update_updated_at();

-- 2.3 route_stops
CREATE TABLE route_stops (
    id               UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
    route_id         UUID    NOT NULL REFERENCES routes(id) ON DELETE CASCADE,
    station_id       UUID    NOT NULL REFERENCES stations(id) ON DELETE RESTRICT,
    stop_order       INT     NOT NULL,
    is_pickup        BOOLEAN NOT NULL DEFAULT TRUE,
    is_dropoff       BOOLEAN NOT NULL DEFAULT TRUE,
    time_offset_mins INT     NOT NULL DEFAULT 0,
    UNIQUE (route_id, stop_order)
);

CREATE INDEX IX_route_stops_route_id ON route_stops (route_id);

-- ============================================================
-- 3. Buses & Seats
-- ============================================================

-- 3.1 buses
CREATE TABLE buses (
    id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    plate_number VARCHAR(20) NOT NULL UNIQUE,
    bus_type     VARCHAR(50) NOT NULL,
    total_seats  INT         NOT NULL,
    floors       INT         NOT NULL DEFAULT 1,
    amenities    JSONB,
    description  TEXT,
    is_active    BOOLEAN     NOT NULL DEFAULT TRUE,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IX_buses_plate_number ON buses (plate_number);
CREATE INDEX IX_buses_bus_type     ON buses (bus_type);

CREATE TRIGGER trg_buses_updated_at
    BEFORE UPDATE ON buses
    FOR EACH ROW EXECUTE FUNCTION fn_update_updated_at();

-- 3.2 seats
CREATE TABLE seats (
    id             UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    bus_id         UUID         NOT NULL REFERENCES buses(id) ON DELETE CASCADE,
    seat_number    VARCHAR(10)  NOT NULL,
    seat_type      VARCHAR(20)  NOT NULL DEFAULT 'standard',
    floor          INT          NOT NULL DEFAULT 1,
    "row"          INT          NOT NULL,
    col            INT          NOT NULL,
    price_modifier DECIMAL(5,2) NOT NULL DEFAULT 1.0,
    is_active      BOOLEAN      NOT NULL DEFAULT TRUE,
    UNIQUE (bus_id, seat_number)
);

CREATE INDEX IX_seats_bus_id ON seats (bus_id);

-- 3.3 bus_images
CREATE TABLE bus_images (
    id         UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    bus_id     UUID         NOT NULL REFERENCES buses(id) ON DELETE CASCADE,
    image_url  VARCHAR(500) NOT NULL,
    is_primary BOOLEAN      NOT NULL DEFAULT FALSE,
    sort_order INT          NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- ============================================================
-- 4. Trips
-- ============================================================

-- 4.1 trips
CREATE TABLE trips (
    id             UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    route_id       UUID          NOT NULL REFERENCES routes(id) ON DELETE RESTRICT,
    bus_id         UUID          NOT NULL REFERENCES buses(id) ON DELETE RESTRICT,
    departure_time TIMESTAMPTZ   NOT NULL,
    arrival_time   TIMESTAMPTZ   NOT NULL,
    base_price     DECIMAL(12,2) NOT NULL,
    status         VARCHAR(20)   NOT NULL DEFAULT 'Scheduled',
    notes          VARCHAR(500),
    created_at     TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX IX_trips_route_id       ON trips (route_id);
CREATE INDEX IX_trips_departure_time ON trips (departure_time);
CREATE INDEX IX_trips_status         ON trips (status);
CREATE INDEX IX_trips_route_time     ON trips (route_id, departure_time);

CREATE TRIGGER trg_trips_updated_at
    BEFORE UPDATE ON trips
    FOR EACH ROW EXECUTE FUNCTION fn_update_updated_at();

-- 4.2 trip_seats
CREATE TABLE trip_seats (
    id              UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    trip_id         UUID          NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
    seat_id         UUID          NOT NULL REFERENCES seats(id) ON DELETE RESTRICT,
    status          VARCHAR(20)   NOT NULL DEFAULT 'Available' CHECK (status IN ('Available', 'Locked', 'Booked')),
    locked_by       UUID          REFERENCES users(id) ON DELETE SET NULL,
    locked_at       TIMESTAMPTZ,
    lock_expires_at TIMESTAMPTZ,
    price           DECIMAL(12,2) NOT NULL,
    UNIQUE (trip_id, seat_id)
);

CREATE INDEX IX_trip_seats_trip_id ON trip_seats (trip_id);

-- ============================================================
-- 5. Bookings & Payments
-- ============================================================

-- 5.1 bookings
CREATE TABLE bookings (
    id              UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_code    VARCHAR(20)   NOT NULL UNIQUE,
    user_id         UUID          REFERENCES users(id) ON DELETE SET NULL,
    trip_id         UUID          NOT NULL REFERENCES trips(id) ON DELETE RESTRICT,
    pickup_stop_id  UUID          REFERENCES route_stops(id) ON DELETE SET NULL,
    dropoff_stop_id UUID          REFERENCES route_stops(id) ON DELETE SET NULL,
    total_amount    DECIMAL(12,2) NOT NULL,
    status          VARCHAR(20)   NOT NULL DEFAULT 'Pending' CHECK (status IN ('Pending', 'Confirmed', 'Cancelled', 'Expired')),
    expires_at      TIMESTAMPTZ,
    contact_name    VARCHAR(100)  NOT NULL,
    contact_phone   VARCHAR(20)   NOT NULL,
    contact_email   VARCHAR(255)  NOT NULL,
    notes           VARCHAR(500),
    created_at      TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX IX_bookings_booking_code ON bookings (booking_code);
CREATE INDEX IX_bookings_user_id      ON bookings (user_id);
CREATE INDEX IX_bookings_trip_id      ON bookings (trip_id);
CREATE INDEX IX_bookings_status       ON bookings (status);
CREATE INDEX IX_bookings_created_at   ON bookings (created_at);
CREATE INDEX IX_bookings_expires_at   ON bookings (expires_at) WHERE status = 'Pending';

CREATE TRIGGER trg_bookings_updated_at
    BEFORE UPDATE ON bookings
    FOR EACH ROW EXECUTE FUNCTION fn_update_updated_at();

-- 5.2 booking_details
CREATE TABLE booking_details (
    id              UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id      UUID          NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
    trip_seat_id    UUID          NOT NULL UNIQUE REFERENCES trip_seats(id) ON DELETE RESTRICT,
    passenger_name  VARCHAR(100)  NOT NULL,
    passenger_phone VARCHAR(20),
    passenger_email VARCHAR(255),
    passenger_id_no VARCHAR(50),
    seat_price      DECIMAL(12,2) NOT NULL,
    is_checked_in   BOOLEAN       NOT NULL DEFAULT FALSE,
    checked_in_at   TIMESTAMPTZ
);

CREATE INDEX IX_booking_details_booking_id ON booking_details (booking_id);

-- 5.3 payments
CREATE TABLE payments (
    id               UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id       UUID          NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
    amount           DECIMAL(12,2) NOT NULL,
    payment_method   VARCHAR(50)   NOT NULL,
    payment_provider VARCHAR(50)   NOT NULL,
    transaction_id   VARCHAR(255)  UNIQUE,
    status           VARCHAR(20)   NOT NULL DEFAULT 'Pending' CHECK (status IN ('Pending', 'Paid', 'Failed', 'Refunded')),
    gateway_response JSONB,
    paid_at          TIMESTAMPTZ,
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX IX_payments_booking_id ON payments (booking_id);

-- ============================================================
-- 6. Reviews & Ratings
-- ============================================================

CREATE TABLE ratings (
    id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    UUID        NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    trip_id    UUID        NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
    booking_id UUID        NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
    rating     INT         NOT NULL CHECK (rating >= 1 AND rating <= 5),
    comment    TEXT,
    is_visible BOOLEAN     NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_id, booking_id)
);

CREATE INDEX IX_ratings_trip_id ON ratings (trip_id);
CREATE INDEX IX_ratings_user_id ON ratings (user_id);

CREATE TRIGGER trg_ratings_updated_at
    BEFORE UPDATE ON ratings
    FOR EACH ROW EXECUTE FUNCTION fn_update_updated_at();

-- ============================================================
-- 7. Notifications
-- ============================================================

CREATE TABLE notifications (
    id         UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    UUID         NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    type       VARCHAR(50)  NOT NULL,
    title      VARCHAR(200) NOT NULL,
    message    TEXT         NOT NULL,
    data       JSONB,
    is_read    BOOLEAN      NOT NULL DEFAULT FALSE,
    read_at    TIMESTAMPTZ,
    created_at TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX IX_notifications_user_id    ON notifications (user_id);
CREATE INDEX IX_notifications_created_at ON notifications (created_at DESC);

-- ============================================================
-- 8. AI Chatbot
-- ============================================================

-- 8.1 chat_sessions
CREATE TABLE chat_sessions (
    id            UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id       UUID         REFERENCES users(id) ON DELETE SET NULL,
    session_token VARCHAR(255) NOT NULL UNIQUE,
    status        VARCHAR(20)  NOT NULL DEFAULT 'Active',
    context       JSONB,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX IX_chat_sessions_user_id       ON chat_sessions (user_id);
CREATE INDEX IX_chat_sessions_session_token ON chat_sessions (session_token);

CREATE TRIGGER trg_chat_sessions_updated_at
    BEFORE UPDATE ON chat_sessions
    FOR EACH ROW EXECUTE FUNCTION fn_update_updated_at();

-- 8.2 chat_messages (BIGSERIAL for performance on high-volume table)
CREATE TABLE chat_messages (
    id          BIGSERIAL   PRIMARY KEY,
    session_id  UUID        NOT NULL REFERENCES chat_sessions(id) ON DELETE CASCADE,
    role        VARCHAR(20) NOT NULL,
    content     TEXT        NOT NULL,
    tokens_used INT,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IX_chat_messages_session_id ON chat_messages (session_id);
CREATE INDEX IX_chat_messages_created_at ON chat_messages (created_at);

-- ============================================================
-- 9. Full-Text Search (Stations)
-- ============================================================

ALTER TABLE stations ADD COLUMN search_vector TSVECTOR;

CREATE INDEX IX_stations_search_vector ON stations USING GIN (search_vector);

CREATE OR REPLACE FUNCTION stations_search_vector_update() RETURNS TRIGGER AS $$
BEGIN
    NEW.search_vector := to_tsvector('simple',
        COALESCE(NEW.name, '') || ' ' || COALESCE(NEW.address, '') || ' ' || COALESCE(NEW.city, ''));
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_stations_search_vector
    BEFORE INSERT OR UPDATE ON stations
    FOR EACH ROW EXECUTE FUNCTION stations_search_vector_update();
