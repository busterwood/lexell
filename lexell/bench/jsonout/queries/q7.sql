-- Two levels, a page: customers, their orders, each order's line items.
select json_build_object('custkey', c.c_custkey, 'name', c.c_name, 'segment', c.c_mktsegment,
                         'orders', coalesce(os.orders, '[]'))
from customer c
left join lateral (
    select json_agg(json_build_object('orderkey', o.o_orderkey, 'date', o.o_orderdate, 'total', o.o_totalprice,
                                      'lines', coalesce(l.lines, '[]')) order by o.o_orderkey) as orders
    from orders o
    left join lateral (
        select json_agg(json_build_object('line', l_linenumber, 'part', l_partkey, 'qty', l_quantity,
                                          'price', l_extendedprice) order by l_linenumber) as lines
        from lineitem where l_orderkey = o.o_orderkey
    ) l on true
    where o.o_custkey = c.c_custkey
) os on true
where c.c_custkey between 1000 and 1009
order by c.c_custkey;
