-- Removes the three tier-ladder demo products and the "Demo" category that held them.
--
-- They existed so a fresh account could walk tier 0 to tier 3 in three orders (catalog V6).
-- That walk is no longer wanted in the catalogue, and hiding them by display_order was only
-- ever a presentation trick: the rows were still live products the API would serve.
--
-- Orders that bought them are unaffected. order_items snapshots product_name, unit_price and
-- thumbnail_url at checkout and there is no foreign key to catalog.products, so order history
-- still renders in full. Only the "view this product" link from such an order now 404s.
--
-- product_images and product_specs cascade on delete, so they need no statement here.
DELETE FROM products WHERE id IN (
  '9c57e463-c2ec-560b-b0ca-c84f6a7a56e7',
  '0c00e340-1aee-5a44-90a5-1b734973daad',
  'a55d0844-ed95-5ca5-b69b-374bcedf9e0e'
);

DELETE FROM categories WHERE id = '4ef9d6be-fda4-514d-871f-3cb98fd5762b';
