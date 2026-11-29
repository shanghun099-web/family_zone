-- 💛 오늘 내 마음: "오늘만 가족에게 보여주기"를 고른 마음만 여기 남는다.
-- '나만 보기'는 서버에 올리지 않는다 (폰 localStorage fz_mood_<식구>).
-- 식구당 하루 한 줄. 가족 암호가 맞아야 읽히고, 오늘·어제 것만 보인다.
-- 쓰기·고치기·지우기는 본인만 (x-member-token → me()). 알림(push) 트리거·백업은 붙이지 않는다.
create table public.mood_checkins (
  member_id  uuid not null references public.members(id) on delete cascade,
  day        date not null,
  cell       text not null check (cell in ('r1','y1','r2','y2','b1','g1','b2','g2')),
  word       text check (word is null or char_length(word) <= 20),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (member_id, day)
);
alter table public.mood_checkins enable row level security;

create policy mood_family_read on public.mood_checkins for select to anon, authenticated
  using ((select public.is_family()) and day >= ((now() at time zone 'Asia/Seoul')::date - 1));
create policy mood_family_ins on public.mood_checkins for insert to anon, authenticated
  with check ((select public.is_family()));
create policy mood_family_upd on public.mood_checkins for update to anon, authenticated
  using ((select public.is_family())) with check ((select public.is_family()));
create policy mood_family_del on public.mood_checkins for delete to anon, authenticated
  using ((select public.is_family()));

create policy mood_mine_ins on public.mood_checkins as restrictive for insert
  with check (member_id = (select public.me()));
create policy mood_mine_upd on public.mood_checkins as restrictive for update
  using (member_id = (select public.me())) with check (member_id = (select public.me()));
create policy mood_mine_del on public.mood_checkins as restrictive for delete
  using (member_id = (select public.me()));

-- 새 마음을 남기면 그 식구의 지난날 마음은 지운다 (지난 마음을 서버에 쌓지 않음)
create function public.mood_drop_old() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.mood_checkins where member_id = new.member_id and day < new.day;
  return new;
end $$;
create trigger mood_drop_old after insert or update on public.mood_checkins
  for each row execute function public.mood_drop_old();
