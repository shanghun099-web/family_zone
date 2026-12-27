-- 🌱 감사한줄 + 🔒 비공개 기도 (2026-12-27)

-- ── 1. 감사한줄 ──
-- 식구당 하루 한 줄. 온 가족이 보고, 지난 것도 계속 남는다.
-- 쓰기·고치기·지우기는 본인만. 알림(push) 트리거·포인트는 붙이지 않는다. 백업에는 넣는다.
create table public.gratitudes (
  member_id  uuid not null references public.members(id) on delete cascade,
  day        date not null default (now() at time zone 'Asia/Seoul')::date,
  content    text not null check (char_length(btrim(content)) between 1 and 200),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (member_id, day)
);
alter table public.gratitudes enable row level security;
revoke all on public.gratitudes from anon, authenticated;
grant select, insert, update, delete on public.gratitudes to anon, authenticated;

create policy gratitudes_family on public.gratitudes for all to anon, authenticated
  using ((select public.is_family())) with check ((select public.is_family()));
create policy gratitudes_mine_ins on public.gratitudes as restrictive for insert
  with check (member_id = (select public.me()));
create policy gratitudes_mine_upd on public.gratitudes as restrictive for update
  using (member_id = (select public.me())) with check (member_id = (select public.me()));
create policy gratitudes_mine_del on public.gratitudes as restrictive for delete
  using (member_id = (select public.me()));

-- 백업 되살리기가 감사한줄·비공개 기도도 되살리게 (표 이름만 끼워 넣음)
do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.restore_backup(text,jsonb,boolean)'::regprocedure) into d;
  n := replace(d, '''prayers'',''prayer_marks'',', '''prayers'',''prayer_marks'',''gratitudes'',''my_prayers'',');
  if n = d then raise exception 'restore_backup: 표 목록 자리를 못 찾았어요'; end if;
  execute n;
end $$;

-- ── 2. 비공개 기도 ──
-- prayers 에 표시만 다는 대신 표를 따로 둔다: 알림 함수(notify)·포인트·가족 책이 모두 prayers 를 통째로 읽으므로,
-- 표가 다르면 어디로도 새지 않는다. 읽기·쓰기 모두 쓴 사람만 (관리자도 앱에서는 못 봄).
-- 드라이브 백업에는 넣는다 (2026-12-27 운영자 요청). 앱이 다른 식구 것은 앞 백업에서 이어받는다.
create table public.my_prayers (
  id          uuid primary key default gen_random_uuid(),
  author_id   uuid not null references public.members(id) on delete cascade,
  kind        text not null default 'request' check (kind in ('request','prayer')),
  content     text not null default '',
  audio_url   text,
  for_member  uuid references public.members(id) on delete set null,
  for_text    text,
  due_on      date,
  answered_at timestamptz,
  answer_note text,
  days        date[] not null default '{}',   -- 내가 기도한 날들
  created_at  timestamptz not null default now()
);
create index my_prayers_author on public.my_prayers (author_id);
create index my_prayers_for_member on public.my_prayers (for_member);
alter table public.my_prayers enable row level security;
revoke all on public.my_prayers from anon, authenticated;
grant select, insert, update, delete on public.my_prayers to anon, authenticated;

create policy my_prayers_mine on public.my_prayers for all to anon, authenticated
  using (author_id = (select public.me())) with check (author_id = (select public.me()));

-- 공개 ↔ 비공개 바꾸기: 옮기다 끊겨도 둘 다 있거나 둘 다 없는 일이 없게 한 번에 (표의 잠금은 그대로 적용됨)
-- 공개로 바꾸면 prayers 에 새로 들어가므로 "기도 제목을 나눴어요" 알림이 간다.
create function public.prayer_move(p_id uuid, p_private boolean) returns void
language plpgsql security invoker set search_path = '' as $$
declare who uuid := public.me(); n int;
begin
  if who is null then raise exception '누구인지 확인하지 못했어요'; end if;
  if p_private then
    insert into public.my_prayers (id, author_id, kind, content, audio_url, for_member, for_text, due_on, answered_at, answer_note, created_at, days)
      select p.id, p.author_id, p.kind, p.content, p.audio_url, p.for_member, p.for_text, p.due_on, p.answered_at, p.answer_note, p.created_at,
             coalesce((select array_agg(k.day order by k.day) from public.prayer_marks k where k.prayer_id = p.id and k.member_id = who), '{}')
      from public.prayers p where p.id = p_id and p.author_id = who;
    get diagnostics n = row_count;
    if n = 0 then raise exception '내 기도만 바꿀 수 있어요'; end if;
    delete from public.prayers where id = p_id and author_id = who;
  else
    insert into public.prayers (id, author_id, kind, content, audio_url, for_member, for_text, due_on, answered_at, answer_note)
      select p.id, p.author_id, p.kind, p.content, p.audio_url, p.for_member, p.for_text, p.due_on, p.answered_at, p.answer_note
      from public.my_prayers p where p.id = p_id and p.author_id = who;
    get diagnostics n = row_count;
    if n = 0 then raise exception '내 기도만 바꿀 수 있어요'; end if;
    delete from public.my_prayers where id = p_id and author_id = who;
  end if;
end $$;
revoke all on function public.prayer_move(uuid, boolean) from public;
grant execute on function public.prayer_move(uuid, boolean) to anon, authenticated;
