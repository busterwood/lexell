-- A flat object per row, a page: one day's orders.
select json_build_object('orderkey', o_orderkey, 'custkey', o_custkey, 'status', o_orderstatus,
                         'total', o_totalprice, 'date', o_orderdate, 'priority', o_orderpriority)
from orders where o_orderdate = date '1995-03-15' order by o_orderkey;
