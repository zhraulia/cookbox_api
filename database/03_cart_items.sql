-- Jalankan sekali setelah memilih database cookbox_app.
-- File ini sengaja terpisah agar aman dijalankan tanpa DROP tabel lama.
USE cookbox_app;

CREATE TABLE IF NOT EXISTS cart_items (
    id         BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id    BIGINT UNSIGNED NOT NULL,
    menu_id    BIGINT UNSIGNED NOT NULL,
    umkm_id    BIGINT UNSIGNED NOT NULL,
    menu_title VARCHAR(255) NOT NULL,
    subtitle   VARCHAR(255) NULL,
    merchant_name VARCHAR(255) NOT NULL,
    image_url  TEXT NULL,
    unit_price INT UNSIGNED NOT NULL,
    quantity   INT UNSIGNED NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    UNIQUE KEY uq_cart_item (user_id, menu_id),
    INDEX idx_cart_user_updated (user_id, updated_at),
    CONSTRAINT fk_cart_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT chk_cart_quantity CHECK (quantity > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
