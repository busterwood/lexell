-- A flat object per row, bulk: a year's orders as jsonb.
select jsonb_build_object('orderkey', o_orderkey, 'custkey', o_custkey, 'status', o_orderstatus,
                          'total', o_totalprice, 'date', o_orderdate, 'priority', o_orderpriority)
from orders where o_orderdate >= date '1995-01-01' and o_orderdate < date '1996-01-01' order by o_orderkey;
