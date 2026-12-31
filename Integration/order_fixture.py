"""Add invented words to the disposable evening before the first index pass."""


def seed(pg) -> None:
    pg.execute(
        """INSERT INTO radio.transcript_model(model,version,settings,run_started,source)
        VALUES('order-example','1','{}',now(),'example')"""
    )
    pg.execute(
        """INSERT INTO radio.transcript(event_key,model,version,state,text,attempts,
        priority,settings,run_started,source,digest)
        SELECT DISTINCT e.event_key,'order-example','1','done','Example words',1,1,
        '{}'::jsonb,now(),'example','example'
        FROM radio.event e JOIN radio.call c ON c.event_id=e.id
        WHERE c.mp3 IS NOT NULL AND e.seconds > 0 AND NOT e.encrypted"""
    )
