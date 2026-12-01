-- Rows as documents, bulk: every customer as jsonb.
select to_jsonb(c) from customer c order by c.c_custkey;
