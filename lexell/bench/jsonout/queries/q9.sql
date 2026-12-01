-- The whole result as one value, a page: a customer range's orders as one json array of row objects.
select json_agg(t order by t.o_orderkey)
from (select o_orderkey, o_orderdate, o_totalprice, o_orderstatus from orders where o_custkey between 1000 and 1009) t;
