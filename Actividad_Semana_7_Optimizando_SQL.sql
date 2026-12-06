/*
ACTIVIDAD FORMATIVA SEMANA 7
OPTIMIZANDO CONSULTAS SQL
Caso: Gestion de colaboradores - SpaceLive Producciones
*/


ALTER SESSION SET NLS_DATE_FORMAT = 'DD/MM/RRRR';

--------------------------------------------------------------------------------
-- CASO 1: BONIFICACION DE TRABAJADORES
--------------------------------------------------------------------------------

-- 1.1. Sinonimos privados para las tablas solicitadas.
CREATE OR REPLACE SYNONYM S_TRABAJADOR
    FOR TRABAJADOR;

CREATE OR REPLACE SYNONYM S_BONO_ANTIGUEDAD
    FOR BONO_ANTIGUEDAD;

CREATE OR REPLACE SYNONYM S_TICKETS_CONCIERTO
    FOR TICKETS_CONCIERTO;

-- Sinonimo privado adicional para consultar el sistema de salud.
CREATE OR REPLACE SYNONYM S_ISAPRE
    FOR ISAPRE;

DECLARE
    V_CANTIDAD NUMBER;
BEGIN
    SELECT COUNT(*)
      INTO V_CANTIDAD
      FROM USER_SEQUENCES
     WHERE SEQUENCE_NAME = 'SEQ_DET_BONIF';

    IF V_CANTIDAD = 0 THEN
        EXECUTE IMMEDIATE
            'CREATE SEQUENCE SEQ_DET_BONIF START WITH 100 INCREMENT BY 10';
    END IF;
END;
/

-- Verificacion de los parametros de la secuencia requerida por la rubrica.
SELECT SEQUENCE_NAME, MIN_VALUE, INCREMENT_BY, LAST_NUMBER
FROM USER_SEQUENCES
WHERE SEQUENCE_NAME = 'SEQ_DET_BONIF';

-- 1.3. Insertar el detalle de bonificaciones.
-- Se genera una fila por ticket. Los trabajadores sin tickets se incluyen
-- solamente cuando cumplen las condiciones de salud y edad indicadas.
-- La antiguedad se calcula con MONTHS_BETWEEN y se relaciona con los rangos
-- de BONO_ANTIGUEDAD mediante una condicion no equijoin.

INSERT INTO DETALLE_BONIFICACIONES_TRABAJADOR
(
    NUM,
    RUT,
    NOMBRE_TRABAJADOR,
    SUELDO_BASE,
    NUM_TICKET,
    DIRECCION,
    SISTEMA_SALUD,
    MONTO,
    BONIF_X_TICKET,
    SIMULACION_X_TICKET,
    SIMULACION_ANTIGUEDAD
)
SELECT
    SEQ_DET_BONIF.NEXTVAL,
    TO_CHAR(T.NUMRUT, 'FM99G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.''') || '-' || T.DVRUT,
    INITCAP(T.NOMBRE || ' ' || T.APPATERNO || ' ' || T.APMATERNO),
    TO_CHAR(T.SUELDO_BASE, 'FM999G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.'''),
    NVL(TO_CHAR(TC.NRO_TICKET), 'No hay info'),
    T.DIRECCION,
    I.NOMBRE_ISAPRE,
    TO_CHAR(NVL(TC.MONTO_TICKET, 0), 'FM$999G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.'''),
    TO_CHAR(
        ROUND(
            NVL(TC.MONTO_TICKET, 0) *
            CASE
                WHEN TC.NRO_TICKET IS NULL THEN 0
                WHEN TC.MONTO_TICKET <= 50000 THEN 0
                WHEN TC.MONTO_TICKET <= 100000 THEN 0.05
                ELSE 0.07
            END
        ),
        'FM$999G999G999G990',
        'NLS_NUMERIC_CHARACTERS='',.''')
    ,
    TO_CHAR(
        ROUND(
            T.SUELDO_BASE +
            NVL(TC.MONTO_TICKET, 0) *
            CASE
                WHEN TC.NRO_TICKET IS NULL THEN 0
                WHEN TC.MONTO_TICKET <= 50000 THEN 0
                WHEN TC.MONTO_TICKET <= 100000 THEN 0.05
                ELSE 0.07
            END
        ),
        'FM$999G999G999G990',
        'NLS_NUMERIC_CHARACTERS='',.''')
    ,
    TO_CHAR(
        ROUND(T.SUELDO_BASE * (1 + NVL(BA.PORCENTAJE, 0))),
        'FM$999G999G999G990',
        'NLS_NUMERIC_CHARACTERS='',.''')
FROM S_TRABAJADOR T
JOIN S_ISAPRE I
    ON I.COD_ISAPRE = T.COD_ISAPRE
LEFT JOIN S_TICKETS_CONCIERTO TC
    ON TC.NUMRUT_T = T.NUMRUT
LEFT JOIN S_BONO_ANTIGUEDAD BA
    ON TRUNC(MONTHS_BETWEEN(TRUNC(SYSDATE), T.FECING) / 12)
       BETWEEN BA.LIMITE_INFERIOR AND BA.LIMITE_SUPERIOR
WHERE
      TC.NRO_TICKET IS NOT NULL
   OR (
        I.PORC_DESCTO_ISAPRE > 4
        AND T.FECNAC IS NOT NULL
        AND TRUNC(MONTHS_BETWEEN(TRUNC(SYSDATE), T.FECNAC) / 12) < 50
      );

COMMIT;

-- Consulta para revisar el resultado del Caso 1.
SELECT *
FROM DETALLE_BONIFICACIONES_TRABAJADOR
ORDER BY
    TO_NUMBER(REPLACE(REPLACE(MONTO, '$', ''), '.', '')) DESC,
    NOMBRE_TRABAJADOR ASC;


--------------------------------------------------------------------------------
-- CASO 2: VISTAS
--------------------------------------------------------------------------------

-- 2.1. Sinonimos privados para las tablas utilizadas en la vista.
CREATE OR REPLACE SYNONYM S_BONO_ESCOLAR
    FOR BONO_ESCOLAR;

CREATE OR REPLACE SYNONYM S_ASIGNACION_FAMILIAR
    FOR ASIGNACION_FAMILIAR;

-- 2.2. Vista de aumentos por nivel de estudios.
-- La subconsulta cuenta las cargas familiares por trabajador usando
-- COUNT(*) y GROUP BY (criterio 1 de la rubrica: subconsultas para agrupar
-- y filtrar datos). La vista usa joins, funciones de caracteres, numericas,
-- fechas (TRUNC/SYSDATE), manejo de nulos (NVL), conversion (TO_CHAR)
-- y formato condicional en los calculos.
-- Se consideran los trabajadores de categoria CAJERO y, adicionalmente,
-- quienes tengan una o dos cargas familiares.

CREATE OR REPLACE VIEW V_AUMENTOS_ESTUDIOS AS
SELECT
    TO_CHAR(T.NUMRUT, 'FM99G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.''') || '-' || T.DVRUT
        AS RUT_TRABAJADOR,
    INITCAP(T.NOMBRE || ' ' || T.APPATERNO || ' ' || T.APMATERNO)
        AS TRABAJADOR,
    BE.DESCRIP
        AS DESCRIP,
    LPAD(TO_CHAR(BE.PORC_BONO), 7, '0')
        AS PCT_ESTUDIOS,
    TO_CHAR(T.SUELDO_BASE, 'FM$999G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.''')
        AS SUELDO_ACTUAL,
    TO_CHAR(ROUND(T.SUELDO_BASE * BE.PORC_BONO / 100),
            'FM$999G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.''')
        AS AUMENTO,
    TO_CHAR(ROUND(T.SUELDO_BASE * (1 + BE.PORC_BONO / 100)),
            'FM$999G999G999G990',
            'NLS_NUMERIC_CHARACTERS='',.''')
        AS SUELDO_AUMENTADO
FROM S_TRABAJADOR T
JOIN S_BONO_ESCOLAR BE
    ON BE.ID_ESCOLAR = T.ID_ESCOLARIDAD_T
LEFT JOIN TIPO_TRABAJADOR TT
    ON TT.ID_CATEGORIA = T.ID_CATEGORIA_T
LEFT JOIN
(
    SELECT
        AF.NUMRUT_T,
        COUNT(*) AS CANTIDAD_CARGAS
    FROM S_ASIGNACION_FAMILIAR AF
    GROUP BY AF.NUMRUT_T
) CARGAS
    ON CARGAS.NUMRUT_T = T.NUMRUT
WHERE
      (
           TT.DESC_CATEGORIA = 'CAJERO'
        OR NVL(CARGAS.CANTIDAD_CARGAS, 0) IN (1, 2)
      )
  AND T.FECING <= TRUNC(SYSDATE);

-- Consulta para revisar la vista con el orden solicitado:
-- porcentaje de bono de estudios y nombre completo, ambos ascendentes.
SELECT *
FROM V_AUMENTOS_ESTUDIOS
ORDER BY PCT_ESTUDIOS ASC, TRABAJADOR ASC;


--------------------------------------------------------------------------------
-- CASO 2 - ETAPA 2: OPTIMIZACION DE CONSULTAS
--------------------------------------------------------------------------------

-- Consulta original: filtro directo por apellido materno.
SELECT
    T.NUMRUT,
    T.FECNAC,
    T.NOMBRE,
    T.APPATERNO,
    T.APMATERNO
FROM TRABAJADOR T
JOIN ISAPRE I
    ON I.COD_ISAPRE = T.COD_ISAPRE
WHERE T.APMATERNO = 'CASTILLO'
ORDER BY 3;

-- Consulta con funcion UPPER.
SELECT
    T.NUMRUT,
    T.FECNAC,
    T.NOMBRE,
    T.APPATERNO,
    T.APMATERNO
FROM TRABAJADOR T
JOIN ISAPRE I
    ON I.COD_ISAPRE = T.COD_ISAPRE
WHERE UPPER(T.APMATERNO) = 'CASTILLO'
ORDER BY 3;

-- 2.3. Indices solicitados para evitar el acceso FULL TABLE SCAN
-- en los filtros por apellido materno.
-- El primer indice es B-Tree; el segundo es basado en funcion.

-- Crear los indices solo si no existen, para permitir volver a ejecutar
-- este bloque sin provocar ORA-00955.
DECLARE
    V_CANTIDAD NUMBER;
BEGIN
    SELECT COUNT(*)
      INTO V_CANTIDAD
      FROM USER_INDEXES
     WHERE INDEX_NAME = 'IDX_TRABAJADOR_APM';

    IF V_CANTIDAD = 0 THEN
        EXECUTE IMMEDIATE
            'CREATE INDEX IDX_TRABAJADOR_APM ON TRABAJADOR (APMATERNO)';
    END IF;

    SELECT COUNT(*)
      INTO V_CANTIDAD
      FROM USER_INDEXES
     WHERE INDEX_NAME = 'IDX_TRABAJADOR_APM_2';

    IF V_CANTIDAD = 0 THEN
        EXECUTE IMMEDIATE
            'CREATE INDEX IDX_TRABAJADOR_APM_2 ON TRABAJADOR (UPPER(APMATERNO))';
    END IF;
END;
/

-- Actualizar estadisticas de la tabla y sus indices para que el optimizador
-- pueda evaluar los nuevos caminos de acceso.
BEGIN
    DBMS_STATS.GATHER_TABLE_STATS(
        OWNNAME => USER,
        TABNAME => 'TRABAJADOR',
        ESTIMATE_PERCENT => 100,
        CASCADE => TRUE
    );
END;
/

-- Consultas para revisar los planes de ejecucion.
-- En SQL Developer: seleccionar cada consulta y usar F10 (Explicar plan).
SELECT
    T.NUMRUT,
    T.FECNAC,
    T.NOMBRE,
    T.APPATERNO,
    T.APMATERNO
FROM TRABAJADOR T
JOIN ISAPRE I
    ON I.COD_ISAPRE = T.COD_ISAPRE
WHERE T.APMATERNO = 'CASTILLO'
ORDER BY 3;

SELECT
    T.NUMRUT,
    T.FECNAC,
    T.NOMBRE,
    T.APPATERNO,
    T.APMATERNO
FROM TRABAJADOR T
JOIN ISAPRE I
    ON I.COD_ISAPRE = T.COD_ISAPRE
WHERE UPPER(T.APMATERNO) = 'CASTILLO'
ORDER BY 3;

COMMIT;
