-- One to many, a page: a customer range's orders, each with its line items as an array (the lateral json_agg a
-- GraphQL engine writes).
select json_build_object('orderkey', o.o_orderkey, 'date', o.o_orderdate, 'total', o.o_totalprice,
                         'lines', coalesce(l.lines, '[]'))
from orders o
left join lateral (
    select json_agg(json_build_object('line', l_linenumber, 'part', l_partkey, 'qty', l_quantity,
                                      'price', l_extendedprice, 'shipped', l_shipdate) order by l_linenumber) as lines
    from lineitem where l_orderkey = o.o_orderkey
) l on true
where o.o_custkey between 1000 and 1009
order by o.o_orderkey;
