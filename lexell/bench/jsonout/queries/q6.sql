-- One to many, bulk: a month's orders, each with its line items.
select json_build_object('orderkey', o.o_orderkey, 'date', o.o_orderdate, 'total', o.o_totalprice,
                         'lines', coalesce(l.lines, '[]'))
from orders o
left join lateral (
    select json_agg(json_build_object('line', l_linenumber, 'part', l_partkey, 'qty', l_quantity,
                                      'price', l_extendedprice, 'shipped', l_shipdate) order by l_linenumber) as lines
    from lineitem where l_orderkey = o.o_orderkey
) l on true
where o.o_orderdate >= date '1995-03-01' and o.o_orderdate < date '1995-04-01'
order by o.o_orderkey;
