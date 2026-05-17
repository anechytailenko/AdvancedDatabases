-- ============================================================================
-- PRACTICE 05: FUNCTIONS, STORED PROCEDURES, AND DATABASE TRIGGERS
-- ============================================================================

-- ============================================================================
-- TASK 1: INPUT VALIDATION VIA DOMAINS (IN, DOMAIN)
-- ============================================================================

CREATE DOMAIN secure_email_address AS VARCHAR(255) CHECK (
    VALUE ~ * '^[A-Za-z0-9._%-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,4}$'
);

CREATE OR REPLACE FUNCTION extract_email_provider(p_email secure_email_address)
    RETURNS VARCHAR
    LANGUAGE plpgsql
AS $$
BEGIN
    RETURN split_part(p_email::TEXT, '@', 2);
END;
$$;

-- Verification Query
SELECT name, email, extract_email_provider(email::secure_email_address) AS provider
FROM users;

-- ============================================================================
-- TASK 2: INTERNAL DECLARATIONS AND CONDITIONAL LOGIC WITHIN FUNCTIONS
-- ============================================================================

CREATE OR REPLACE FUNCTION classify_user_loyalty(
    p_user_id users.user_id%TYPE,
    OUT p_name users.name%TYPE,
    OUT p_order_count INTEGER,
    OUT p_loyalty_tier VARCHAR(50)
)
    LANGUAGE plpgsql
AS $$
DECLARE
    v_order_count INTEGER;
BEGIN
    SELECT u.name, COUNT(o.order_id)
    INTO p_name, v_order_count
    FROM users u
             LEFT JOIN orders o ON u.user_id = o.user_id
    WHERE u.user_id = p_user_id
    GROUP BY u.user_id, u.name;

    p_order_count := COALESCE(v_order_count, 0);

    IF p_order_count > 5 THEN
        p_loyalty_tier := 'Loyal Customer';
    ELSE
        p_loyalty_tier := 'Standard Customer';
    END IF;

    RETURN;
END;
$$;

-- Verification Queries
SELECT * FROM classify_user_loyalty ('U000001');

SELECT * FROM classify_user_loyalty ('U000006');

-- ============================================================================
-- TASK 3: TRANSACTIONAL MULTI-TABLE ORCHESTRATION WITHIN PROCEDURES
-- ============================================================================

CREATE OR REPLACE PROCEDURE place_single_item_order(
    p_order_id      orders.order_id%TYPE,
    p_user_id       orders.user_id%TYPE,
    p_order_date    orders.order_date%TYPE,
    p_order_status  orders.order_status%TYPE,
    p_order_item_id order_items.order_item_id%TYPE,
    p_product_id    order_items.product_id%TYPE,
    p_quantity      order_items.quantity%TYPE,
    p_item_price    order_items.item_price%TYPE
)
    LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO orders (order_id, user_id, order_date, order_status)
    VALUES (p_order_id, p_user_id, p_order_date, p_order_status);

    INSERT INTO order_items (order_item_id, order_id, order_date, product_id, quantity, item_price)
    VALUES (p_order_item_id, p_order_id, p_order_date, p_product_id, p_quantity, p_item_price);

    COMMIT;
END;
$$;

-- Verification Block
CALL place_single_item_order (
    'O-2025-8888',
    'U000001',
    '2025-04-12 10:15:00',
    'processing',
    'OI-2025-9999',
    'P000001',
    3,
    45.50
);

SELECT * FROM orders WHERE order_id = 'O-2025-8888';

SELECT * FROM order_items WHERE order_id = 'O-2025-8888';

-- ============================================================================
-- TASK 4: MASTERING DATABASE TRIGGERS
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 4.1 BEFORE Trigger: Automating Business Rules
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION check_order_modification_eligibility()
    RETURNS TRIGGER
    LANGUAGE plpgsql
AS $$
DECLARE
    v_current_status order_status_enum;
BEGIN
    SELECT order_status INTO v_current_status
    FROM orders
    WHERE order_id = NEW.order_id
      AND order_date = NEW.order_date;

    IF v_current_status IN ('completed', 'shipped') THEN
        RAISE EXCEPTION 'Cannot modify items. The parent order status is already: %', v_current_status;
    END IF;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_prevent_isolated_order_items
    BEFORE INSERT OR UPDATE ON order_items
    FOR EACH ROW
EXECUTE FUNCTION check_order_modification_eligibility();

-- Test Case A: Successful Write (Modifying item linked to an open/processing order)
-- (Assuming 'O-2025-8888' from Task 3 is currently in 'processing' status)
UPDATE order_items
SET
    quantity = 5
WHERE
    order_item_id = 'OI-2025-9999';

-- Test Case B: Blocked Write (Attempting to modify an item linked to a completed order)
UPDATE order_items SET quantity = 10 WHERE order_id = 'O00000006';

-- ----------------------------------------------------------------------------
-- 4.2 AFTER Trigger: Auditing and History Tracking
-- ----------------------------------------------------------------------------

CREATE TABLE order_status_logs (
    log_id SERIAL PRIMARY KEY,
    order_id VARCHAR(50) NOT NULL,
    old_status order_status_enum,
    new_status order_status_enum,
    changed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE OR REPLACE FUNCTION audit_order_status_transitions()
    RETURNS TRIGGER
    LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO order_status_logs (order_id, old_status, new_status)
    VALUES (NEW.order_id, OLD.order_status, NEW.order_status);

    RETURN NULL;
END;
$$;

CREATE OR REPLACE TRIGGER trg_log_order_status_updates
    AFTER UPDATE ON orders
    FOR EACH ROW
    WHEN (NEW.order_status IS DISTINCT FROM OLD.order_status)
EXECUTE FUNCTION audit_order_status_transitions();

-- Verification Execution Block
UPDATE orders
SET
    order_status = 'shipped'
WHERE
    order_id = 'O-2025-8888';

SELECT * FROM order_status_logs;