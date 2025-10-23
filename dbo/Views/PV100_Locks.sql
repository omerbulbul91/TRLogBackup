Create   View dbo.PV100_Locks
As
Select  L.request_session_id As SPID,
        DB_NAME(L.resource_database_id) As DatabaseName,
        O.name As LockedObjectName,
        P.object_id As LockedObjectId,
        L.resource_type As LockedResource,
        L.request_mode As LockType,
        ST.text As SqlStatementText,

        ES.login_name As LoginName,
        ES.host_name As HostName,
        TST.is_user_transaction As IsUserTransaction,
        AT.name As TransactionName

From    sys.dm_tran_locks L
        Left Join sys.partitions P On P.hobt_id = L.resource_associated_entity_id
        Left Join sys.objects O On O.object_id = P.object_id
        Left Join sys.dm_exec_sessions ES On ES.session_id = L.request_session_id
        Left Join sys.dm_tran_session_transactions TST On ES.session_id = TST.session_id
        Left Join sys.dm_tran_active_transactions AT On TST.transaction_id = AT.transaction_id
        Left Join sys.dm_exec_requests ER On AT.transaction_id = ER.transaction_id
        Cross Apply sys.dm_exec_sql_text(ER.sql_handle) As ST
Where   L.resource_database_id = DB_ID()

GO

