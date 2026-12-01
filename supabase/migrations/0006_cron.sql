-- Çizle: zamanlanmış işler. pg_cron yoksa (ör. yerel test) hiçbir şey yapmaz.
do $$
begin
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron yok, zamanlanmış işler atlandı';
    return;
  end if;
  create extension if not exists pg_cron;
  perform cron.unschedule(jobid) from cron.job where jobname in ('cizle-tick', 'cizle-cleanup');
  perform cron.schedule('cizle-tick', '10 seconds', 'select private.tick_due_rooms()');
  perform cron.schedule('cizle-cleanup', '23 3 * * *', 'select private.cleanup()');
end $$;
