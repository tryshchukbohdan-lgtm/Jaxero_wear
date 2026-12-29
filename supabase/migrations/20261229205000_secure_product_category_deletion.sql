create or replace function public.delete_product_category(
  p_category_id text,
  p_product_target_id text,
  p_subcategories_action text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_descendant_ids text[];
  v_category_ids_to_delete text[];
  v_product_target_id text;
  v_product_count integer := 0;
  v_moved_product_count integer := 0;
begin
  if not coalesce(public.is_store_admin(), false) then
    raise exception 'Store administrator access is required';
  end if;

  if p_category_id is null or length(btrim(p_category_id)) = 0 then
    raise exception 'A category ID is required';
  end if;

  if p_subcategories_action is null
    or p_subcategories_action not in ('promote', 'delete') then
    raise exception 'Invalid subcategory action';
  end if;

  perform 1
  from public.product_categories as category
  where category.id = p_category_id
  for update;

  if not found then
    raise exception 'Category not found';
  end if;

  with recursive descendants(id) as (
    select child.id
    from public.product_categories as child
    where child.parent_id = p_category_id
    union
    select child.id
    from public.product_categories as child
    join descendants as parent on child.parent_id = parent.id
  )
  select coalesce(array_agg(descendants.id), array[]::text[])
  into v_descendant_ids
  from descendants;

  if p_subcategories_action = 'delete' then
    v_category_ids_to_delete := array[p_category_id] || v_descendant_ids;
  else
    v_category_ids_to_delete := array[p_category_id];
  end if;

  v_product_target_id := nullif(btrim(p_product_target_id), '');
  if v_product_target_id is not null then
    if v_product_target_id = any(v_category_ids_to_delete) then
      raise exception 'Products cannot be moved into a category being deleted';
    end if;

    perform 1
    from public.product_categories as category
    where category.id = v_product_target_id;

    if not found then
      raise exception 'Product destination category not found';
    end if;
  else
    v_product_target_id := 'uncategorized';
  end if;

  select count(*)::integer
  into v_product_count
  from public.products as product
  where product.category = any(v_category_ids_to_delete);

  if v_product_count > 0 then
    update public.products as product
    set category = v_product_target_id
    where product.category = any(v_category_ids_to_delete);
    get diagnostics v_moved_product_count = row_count;
  end if;

  if p_subcategories_action = 'promote' then
    update public.product_categories as child
    set parent_id = null
    where child.parent_id = p_category_id;
  else
    update public.product_categories as descendant
    set parent_id = null
    where descendant.id = any(v_descendant_ids);
  end if;

  delete from public.product_categories as category
  where category.id = any(v_category_ids_to_delete);

  return jsonb_build_object(
    'moved_products', v_moved_product_count,
    'deleted_subcategories',
      case when p_subcategories_action = 'delete' then coalesce(cardinality(v_descendant_ids), 0) else 0 end
  );
end;
$$;

revoke all on function public.delete_product_category(text, text, text) from public, anon;
grant execute on function public.delete_product_category(text, text, text) to authenticated;
