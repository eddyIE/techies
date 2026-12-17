-- Real photographs for the gift catalogue, replacing the picsum.photos placeholders from V1.
--
-- A picsum seed returns a stable but arbitrary photograph: the "Ốp lưng silicon" reward
-- showed a landscape. These are the shop photographs for the nearest real equivalent of
-- each reward, chosen so the picture matches the name a customer reads.
--
-- Hotlinked to the same retailer CDNs the catalogue already uses (catalog V4). They are
-- outside our control, so a URL can rotate; that is accepted for a non-published
-- university demo and is the existing trade-off, not a new one.
--
-- The wattage on the charger does not match the reward exactly (the photograph is a 65W
-- brick, the reward is 25W). Subject over specification: a charger that looks like a
-- charger beats a correct number nobody can see in a thumbnail.
UPDATE gifts SET image_url = 'https://cdn2.cellphones.com.vn/insecure/rs:fill:0:0/q:90/plain/https://cellphones.com.vn/media/catalog/product/o/p/op-lung-iphone-15-pro-uag-monarch.png'
 WHERE id = 'ce2eb2ca-a432-5d29-9755-1f4f1abf2a14';   -- Ốp lưng silicon

UPDATE gifts SET image_url = 'https://cdn2.cellphones.com.vn/insecure/rs:fill:0:0/q:90/plain/https://cellphones.com.vn/media/catalog/product/c/a/cap-anker-544-usb-c-to-usb-c-140w-a80f1h31-0-9m.png'
 WHERE id = 'fa31e0b6-78d5-5739-a025-965512251dd0';   -- Cáp sạc USB-C 1m

UPDATE gifts SET image_url = 'https://cdn2.cellphones.com.vn/insecure/rs:fill:0:0/q:90/plain/https://cellphones.com.vn/media/catalog/product/t/a/tai-nghe-co-day-sennheiser-type-c-cx-80u_3_.png'
 WHERE id = '1d61e4c8-962b-55bd-b0c9-f6c1045571ab';   -- Tai nghe có dây

UPDATE gifts SET image_url = 'https://cdn.shopify.com/s/files/1/0493/9834/9974/products/A2663111-Anker_715_Charger_Nano_II_65W.png?v=1767756360'
 WHERE id = 'f0fb47a7-58e4-576e-9470-3b91dc212271';   -- Củ sạc nhanh 25W

UPDATE gifts SET image_url = 'https://cdn2.cellphones.com.vn/insecure/rs:fill:0:0/q:90/plain/https://cellphones.com.vn/media/catalog/product/t/a/tai-nghe-bluetooth-tws-philips-tat3020_1_.png'
 WHERE id = '5a895aa7-839d-5f07-9729-7f3a68806ac1';   -- Tai nghe Bluetooth

UPDATE gifts SET image_url = 'https://cdn2.cellphones.com.vn/insecure/rs:fill:0:0/q:90/plain/https://cellphones.com.vn/media/catalog/product/p/i/pin-sac-du-phong-energizer-10000mah-3-7v-li-polymer-ue10026bk_2_.png'
 WHERE id = 'e20b380a-f62c-56eb-9ba4-f7cbf404ee5c';   -- Pin sạc dự phòng 10.000mAh

UPDATE gifts SET image_url = 'https://cdn.tgdd.vn/Products/Images/7077/310858/samsung-galaxy-watch6-classic-47-mm-bac-ksp-600x600.jpg'
 WHERE id = '378bdc0f-8cea-57b3-a646-86b07ac39296';   -- Đồng hồ thông minh
