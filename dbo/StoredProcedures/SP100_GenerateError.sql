CREATE Proc dbo.SP100_GenerateError (@ITProcName Varchar(100))
As Begin
    Set NoCount On;

    Declare @Report Cursor;
    Declare @reference_name sysname, @cursor_name sysname, @cursor_scope SmallInt, @status SmallInt, @model SmallInt
          , @concurrency SmallInt, @scrollable SmallInt, @open_status SmallInt, @cursor_rows Int
          , @fetch_status SmallInt, @column_count SmallInt, @row_count Int  --smallint,
          , @last_operation SmallInt, @cursor_handle Int;

    -- Execute sp_cursor_list into the cursor variable.
    Exec sys.sp_cursor_list @cursor_return = @Report Output, @cursor_scope = 2;

    -- Fetch all the rows from the sp_cursor_list output cursor.
    Fetch Next From @Report
    Into @reference_name, @cursor_name, @cursor_scope, @status, @model, @concurrency, @scrollable, @open_status
       , @cursor_rows, @fetch_status, @column_count, @row_count, @last_operation, @cursor_handle;

    While (@@FETCH_STATUS = 0) Begin
        Exec ('Close ' + @cursor_name);

        Exec ('Deallocate ' + @cursor_name);

        Fetch Next From @Report
        Into @reference_name, @cursor_name, @cursor_scope, @status, @model, @concurrency, @scrollable, @open_status
           , @cursor_rows, @fetch_status, @column_count, @row_count, @last_operation, @cursor_handle;
    End;

    -- Close and deallocate the cursor from sp_cursor_list.
    Close @Report;
    Deallocate @Report;

    -------------------------------------------
    If @@TRANCOUNT > 0
        Rollback Transaction;

    Declare @ErrorMessage NVarchar(4000), @ErrorSeverity Int, @ErrorState Int, @ErrorProc NVarchar(126), @ErrorLine Int
          , @ErrorNumber Varchar(100), @NativeErrorNumber Varchar(10);

    Select  @ErrorProc = ISNULL(ERROR_PROCEDURE(), 'Unknown Procedure'), @ErrorSeverity = 16
          , @ErrorState = ERROR_STATE(), @ErrorLine = ERROR_LINE(), @ErrorNumber = ERROR_NUMBER();

    If @ErrorProc = 'dbo.SP100_GenerateError' Or @ErrorProc = 'SP100_GenerateError' Begin
        Set @ErrorProc = @ITProcName;
        Set @ErrorLine = -99;
    End;

    Set @NativeErrorNumber = '';

    If ERROR_NUMBER() < 50000
        Set @NativeErrorNumber = '@' + CONVERT(Varchar(8), ERROR_NUMBER()) + '@';

    If @ErrorState = 0
        Set @ErrorState = 1;

    Select  @ErrorMessage = CHAR(13) + N'Konum' + CHAR(9) + N': ' + @ErrorProc + CHAR(13) + N'Satır' + CHAR(9) + N': '
                            + N'<' + CAST(@ErrorLine As Varchar(5)) + N'>' + CHAR(13) + N'Mesaj' + CHAR(9) + N': '
                            + @NativeErrorNumber + ERROR_MESSAGE();

    -- . Boş Olan Mesajların ve bunlara ait Char(13) lerin silinmesi.
    Set @ErrorMessage = REPLACE(@ErrorMessage, 'Satır' + CHAR(9) + ': ' + '<-99>' + CHAR(13), '');
    Set @ErrorMessage = REPLACE(@ErrorMessage, 'Mesaj' + CHAR(9) + ': ' + CHAR(13), '');

    If @ErrorNumber = '1205' Begin ----
        Declare @DeadlockSqlMsg Xml;

        -- get our deadlock info FROM the VIEW
        Set @DeadlockSqlMsg = '<TransactionLocks>'
                              + (Select     SPID, DatabaseName, LockedObjectName, LockedObjectId, LockedResource, LockType
                                          , SqlStatementText, LoginName, HostName, IsUserTransaction, TransactionName
                                 From       dbo.PV100_Locks
                                 Order By   SPID
                                For Xml Path('TransactionLock')) + '</TransactionLocks>';

        Declare @ErrorMessage1205 Varchar(2048);

        -- 'HN:' + dbo.IThostName() + ' # ' +  
        Set @ErrorMessage1205 = 'UN:' + SUSER_NAME() + ' # ' + 'EP:' + @ErrorProc + ' # ' + 'EL:'
                                + CAST(@ErrorLine As Varchar(5)) + ' # ' + 'ET:' + CONVERT(Varchar(100), GETDATE(), 21)
                                + ' # ' + 'EM:' + ERROR_MESSAGE() + CAST(ISNULL(@DeadlockSqlMsg, '') As NVarchar(Max));

        Raiserror(@ErrorMessage1205, @ErrorSeverity, @ErrorState) With Log;
    End;
    Else Begin
        Raiserror(@ErrorMessage, @ErrorSeverity, @ErrorState);
    End;
End;

GO

