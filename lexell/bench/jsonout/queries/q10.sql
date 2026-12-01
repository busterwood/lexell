-- The whole result as one value, bulk: every customer in one json array.
select json_agg(t order by t.c_custkey)
from (select c_custkey, c_name, c_nationkey, c_acctbal, c_mktsegment from customer) t;
