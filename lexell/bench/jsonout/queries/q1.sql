-- Rows as documents, a page: one customer range's orders, each a whole row as json.
select to_json(o) from orders o where o.o_custkey between 1000 and 1009 order by o.o_orderkey;
