-- Gives the Function App's managed identity access to the database.
--
-- Run once in the portal Query editor, connected to the database (not "master")
-- as the Entra admin. The managed identity has the same name as the Function App.
-- It only needs to read and write rows; it never creates or alters tables.

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'func-videogames-dev-001')
    CREATE USER [func-videogames-dev-001] FROM EXTERNAL PROVIDER;
GO

ALTER ROLE db_datareader ADD MEMBER [func-videogames-dev-001];
ALTER ROLE db_datawriter ADD MEMBER [func-videogames-dev-001];
GO

-- Check the result (should list the two roles)
SELECT r.name AS role_name, m.name AS member_name
FROM sys.database_role_members rm
JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
WHERE m.name = N'func-videogames-dev-001';
