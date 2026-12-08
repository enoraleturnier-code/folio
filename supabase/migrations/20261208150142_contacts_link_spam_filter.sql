-- Anti-spam formulaire de contact (08/12).
--
-- Contexte : spam publicitaire récurrent (domaines jetables `*.my.id`, adresse
-- différente à chaque envoi, donc la limite par e-mail de contacts_recent_count
-- ne sert à rien). Point commun de tous ces messages : un lien.
--
-- Choix : on ne REFUSE pas l'insertion (le bot verrait l'erreur et s'adapterait),
-- on la range silencieusement en `archived` et on ne déclenche pas la
-- notification admin. Le message reste consultable dans "Messages reçus" >
-- Archivé en cas de faux positif.

create or replace function public.contact_text_has_link(p_text text)
returns boolean
language sql
immutable
set search_path to 'public'
as $$
  select coalesce(p_text, '') ~* (
    -- schéma explicite ou www.
    '(https?://|www\.)'
    -- ou domaine nu (ex. "dropshare.online/fr/..."), sauf s'il suit un "@"
    -- (une adresse e-mail laissée dans le message n'est pas un lien)
    || '|(^|[^@a-z0-9.-])[a-z0-9-]+(\.[a-z0-9-]+)*\.(online|site|xyz|top|shop|store|link|click|live|life|app|io|co|com|net|org|info|biz|me|id|ru|cn)(/|\M)'
  );
$$;

create or replace function public.contacts_flag_link_spam()
returns trigger
language plpgsql
set search_path to 'public'
as $$
begin
  -- Les admins ne passent jamais par ce formulaire ; on ne touche qu'aux
  -- insertions anon / visiteurs.
  if coalesce(get_my_role(), '') <> 'admin'
     and (contact_text_has_link(new.message) or contact_text_has_link(new.name)) then
    new.status := 'archived';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_contacts_flag_link_spam on public.contacts;
create trigger trg_contacts_flag_link_spam
  before insert on public.contacts
  for each row execute function public.contacts_flag_link_spam();

-- La notification admin ne part plus que pour les messages restés `new`.
drop trigger if exists trg_webhook_contact_created on public.contacts;
create trigger trg_webhook_contact_created
  after insert on public.contacts
  for each row
  when (new.status = 'new')
  execute function dispatch_webhook('webhook-contact-created');

revoke execute on function public.contacts_flag_link_spam() from public, anon, authenticated;
