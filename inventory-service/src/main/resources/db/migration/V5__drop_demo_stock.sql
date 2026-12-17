-- Drops the stock rows for the tier-ladder demo products, removed from the catalogue in
-- catalog V7. Kept in step with that migration: stock for a product that no longer exists
-- would be read by nothing and would still be returned by GET /api/stock.
DELETE FROM stock_items WHERE product_id IN (
  '9c57e463-c2ec-560b-b0ca-c84f6a7a56e7',
  '0c00e340-1aee-5a44-90a5-1b734973daad',
  'a55d0844-ed95-5ca5-b69b-374bcedf9e0e'
);
