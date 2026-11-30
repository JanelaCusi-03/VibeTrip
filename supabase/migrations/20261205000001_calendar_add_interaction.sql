-- Entregable 9: nueva señal explícita "calendar_add" (agendar una visita en
-- el calendario, peso +0.90). Va en su propia migración porque un valor nuevo
-- de ENUM no puede usarse en la misma transacción en que se agrega.
ALTER TYPE interaction_type ADD VALUE IF NOT EXISTS 'calendar_add';
