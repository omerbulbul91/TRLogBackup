Create   Procedure Recover_Deleted_Data_Proc
    @Database_Name NVarchar(Max), @SchemaName_n_TableName NVarchar(Max), @Date_From DATETIME = '1900/01/01'
  , @Date_To DATETIME = '9999/12/31'
As Begin
    Begin Try
        Declare @RowLogContents VARBINARY(8000)
        Declare @TransactionID NVarchar(Max)
        Declare @AllocUnitID BIGINT
        Declare @AllocUnitName NVarchar(Max)
        Declare @SQL NVarchar(Max)
        Declare @Compatibility_Level Int

        Select  @Compatibility_Level = dtb.compatibility_level From master.sys.databases dtb Where  dtb.name = @Database_Name

        If ISNULL(@Compatibility_Level, 0) <= 80 Begin
            Raiserror('The compatibility level should be equal to or greater SQL SERVER 2005 (90)', 16, 1)

            Return
        End

        If (Select  COUNT(*)From INFORMATION_SCHEMA.TABLES Where TABLE_SCHEMA + '.' + TABLE_NAME = @SchemaName_n_TableName) = 0 Begin
            Raiserror('Could not found the table in the defined database', 16, 1)

            Return
        End

        Declare @bitTable Table (ID Int, Bitvalue Int)

        --Create table to set the bit position of one byte.
        Insert Into @bitTable
        Select  0, 2
        Union All
        Select  1, 2
        Union All
        Select  2, 4
        Union All
        Select  3, 8
        Union All
        Select  4, 16
        Union All
        Select  5, 32
        Union All
        Select  6, 64
        Union All
        Select  7, 128

        --Create table to collect the row data.
        Declare @DeletedRecords Table ([Row ID] Int Identity(1, 1)
                                     , RowLogContents VARBINARY(8000)
                                     , AllocUnitID BIGINT
                                     , [Transaction ID] NVarchar(Max)
                                     , FixedLengthData SmallInt
                                     , TotalNoOfCols SmallInt
                                     , NullBitMapLength SmallInt
                                     , NullBytes VARBINARY(8000)
                                     , TotalNoofVarCols SmallInt
                                     , ColumnOffsetArray VARBINARY(8000)
                                     , VarColumnStart SmallInt
                                     , [Slot ID] Int
                                     , NullBitMap Varchar(Max))
        --Create a common table expression to get all the row data plus how many bytes we have for each row.
        ;

        With RowData As (
            Select  [RowLog Contents 0] As RowLogContents, AllocUnitId As AllocUnitID
                  , [Transaction ID] As [Transaction ID]

                                                                                                                                --[Fixed Length Data] = Substring (RowLog content 0, Status Bit A+ Status Bit B + 1,2 bytes)
                  , CONVERT(SmallInt, CONVERT(BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2)))) As FixedLengthData --@FixedLengthData

                                                                                                                                -- [TotalnoOfCols] =  Substring (RowLog content 0, [Fixed Length Data] + 1,2 bytes)
                  , CONVERT(
                        Int
                      , CONVERT(
                            BINARY(2)
                            , REVERSE(
                              SUBSTRING(
                              [RowLog Contents 0]
                              , CONVERT(SmallInt, CONVERT(BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2))))
                                + 1, 2)))) As TotalNoOfCols

                                                                                                                                --[NullBitMapLength]=ceiling([Total No of Columns] /8.0)
                  , CONVERT(
                        Int
                      , CEILING(
                            CONVERT(
                                Int
                              , CONVERT(
                                    BINARY(2)
                                    , REVERSE(
                                      SUBSTRING(
                                      [RowLog Contents 0]
                                      , CONVERT(
                                        SmallInt, CONVERT(BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2))))
                                        + 1, 2)))) / 8.0)) As NullBitMapLength

                                                                                                                                --[Null Bytes] = Substring (RowLog content 0, Status Bit A+ Status Bit B + [Fixed Length Data] +1, [NullBitMapLength] )
                  , SUBSTRING(
                        [RowLog Contents 0]
                      , CONVERT(SmallInt, CONVERT(BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2)))) + 3
                      , CONVERT(
                            Int
                          , CEILING(
                                CONVERT(
                                    Int
                                  , CONVERT(
                                        BINARY(2)
                                        , REVERSE(
                                          SUBSTRING(
                                          [RowLog Contents 0]
                                          , CONVERT(
                                            SmallInt
                                            , CONVERT(BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2))))
                                            + 1, 2)))) / 8.0))) As NullBytes

                                                                                                                                --[TotalNoofVarCols] = Substring (RowLog content 0, Status Bit A+ Status Bit B + [Fixed Length Data] +1, [Null Bitmap length] + 2 )
                  , (Case When SUBSTRING([RowLog Contents 0], 1, 1) In (0x10, 0x30, 0x70) Then
                              CONVERT(
                                  Int
                                , CONVERT(
                                      BINARY(2)
                                    , REVERSE(
                                          SUBSTRING(
                                              [RowLog Contents 0]
                                            , CONVERT(
                                                  SmallInt
                                                  , CONVERT(
                                                    BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2)))) + 3
                                              + CONVERT(
                                                    Int
                                                  , CEILING(
                                                        CONVERT(
                                                            Int
                                                          , CONVERT(
                                                                BINARY(2)
                                                                , REVERSE(
                                                                  SUBSTRING(
                                                                  [RowLog Contents 0]
                                                                  , CONVERT(
                                                                    SmallInt
                                                                    , CONVERT(
                                                                      BINARY(2)
                                                                      , REVERSE(
                                                                        SUBSTRING([RowLog Contents 0], 2 + 1, 2)))) + 1
                                                                  , 2)))) / 8.0)), 2))))
                          Else Null End) As TotalNoofVarCols

                                                                                                                                --[ColumnOffsetArray]= Substring (RowLog content 0, Status Bit A+ Status Bit B + [Fixed Length Data] +1, [Null Bitmap length] + 2 , [TotalNoofVarCols]*2 )
                  , (Case When SUBSTRING([RowLog Contents 0], 1, 1) In (0x10, 0x30, 0x70) Then
                              SUBSTRING(
                                  [RowLog Contents 0]
                                , CONVERT(
                                      SmallInt, CONVERT(BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2))))
                                  + 3
                                  + CONVERT(
                                        Int
                                      , CEILING(
                                            CONVERT(
                                                Int
                                              , CONVERT(
                                                    BINARY(2)
                                                    , REVERSE(
                                                      SUBSTRING(
                                                      [RowLog Contents 0]
                                                      , CONVERT(
                                                        SmallInt
                                                        , CONVERT(
                                                          BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2))))
                                                        + 1, 2)))) / 8.0)) + 2
                                , (Case When SUBSTRING([RowLog Contents 0], 1, 1) In (0x10, 0x30, 0x70) Then
                                            CONVERT(
                                                Int
                                              , CONVERT(
                                                    BINARY(2)
                                                  , REVERSE(
                                                        SUBSTRING(
                                                            [RowLog Contents 0]
                                                          , CONVERT(
                                                                SmallInt
                                                                , CONVERT(
                                                                  BINARY(2)
                                                                  , REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2))))
                                                            + 3
                                                            + CONVERT(
                                                                  Int
                                                                , CEILING(
                                                                      CONVERT(
                                                                          Int
                                                                        , CONVERT(
                                                                              BINARY(2)
                                                                              , REVERSE(
                                                                                SUBSTRING(
                                                                                [RowLog Contents 0]
                                                                                , CONVERT(
                                                                                  SmallInt
                                                                                  , CONVERT(
                                                                                    BINARY(2)
                                                                                    , REVERSE(
                                                                                      SUBSTRING(
                                                                                      [RowLog Contents 0], 2 + 1, 2))))
                                                                                  + 1, 2)))) / 8.0)), 2))))
                                        Else Null End) * 2)
                          Else Null End) As ColumnOffsetArray

                                                                                                                                --  Variable column Start = Status Bit A+ Status Bit B + [Fixed Length Data] + [Null Bitmap length] + 2+([TotalNoofVarCols]*2)
                  , Case When SUBSTRING([RowLog Contents 0], 1, 1) In (0x10, 0x30, 0x70) Then
                  ( CONVERT(SmallInt, CONVERT(BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2)))) + 4
                    + CONVERT(
                          Int
                        , CEILING(
                              CONVERT(
                                  Int
                                , CONVERT(
                                      BINARY(2)
                                      , REVERSE(
                                        SUBSTRING(
                                        [RowLog Contents 0]
                                        , CONVERT(
                                          SmallInt
                                          , CONVERT(BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2)))) + 1
                                        , 2)))) / 8.0))
                    + ((Case When SUBSTRING([RowLog Contents 0], 1, 1) In (0x10, 0x30, 0x70) Then
                                 CONVERT(
                                     Int
                                   , CONVERT(
                                         BINARY(2)
                                       , REVERSE(
                                             SUBSTRING(
                                                 [RowLog Contents 0]
                                               , CONVERT(
                                                     SmallInt
                                                     , CONVERT(
                                                       BINARY(2), REVERSE(SUBSTRING([RowLog Contents 0], 2 + 1, 2))))
                                                 + 3
                                                 + CONVERT(
                                                       Int
                                                     , CEILING(
                                                           CONVERT(
                                                               Int
                                                             , CONVERT(
                                                                   BINARY(2)
                                                                   , REVERSE(
                                                                     SUBSTRING(
                                                                     [RowLog Contents 0]
                                                                     , CONVERT(
                                                                       SmallInt
                                                                       , CONVERT(
                                                                         BINARY(2)
                                                                         , REVERSE(
                                                                           SUBSTRING([RowLog Contents 0], 2 + 1, 2))))
                                                                       + 1, 2)))) / 8.0)), 2))))
                             Else Null End) * 2))
                         Else Null End As VarColumnStart, [Slot ID]
            From    sys.fn_dblog(Null, Null)
            Where   AllocUnitID In (Select  allocunits.allocation_unit_id
                                    From    sys.allocation_units allocunits
                                            Inner Join sys.partitions partitions On
                                                       (allocunits.type In (1, 3)
                                                     And  partitions.hobt_id = allocunits.container_id)
                                                       Or (allocunits.type = 2
                                                        And   partitions.partition_id = allocunits.container_id)
                                    Where   partitions.object_id = OBJECT_ID('' + @SchemaName_n_TableName + ''))
                    And Context In ('LCX_MARK_AS_GHOST', 'LCX_HEAP')
                    And   Operation In ('LOP_DELETE_ROWS')
                    And SUBSTRING([RowLog Contents 0], 1, 1) In (0x10, 0x30, 0x70)

                    /*Use this subquery to filter the date*/
                    And [Transaction ID] In (Select Distinct
                                                    [Transaction ID]
                                             From   sys.fn_dblog(Null, Null)
                                             Where  Context In ('LCX_NULL')
                                                    And Operation In ('LOP_BEGIN_XACT')
                                                    And [Transaction Name] In ('DELETE', 'user_transaction')
                                                    And CONVERT(NVarchar(11), [Begin Time])
                                                    Between @Date_From And @Date_To)
        )
            --Use this technique to repeate the row till the no of bytes of the row.
           , N1 (n) As (Select  1 Union All Select  1), N2 (n) As (Select   1 From  N1 X, N1 Y)
           , N3 (n) As (Select  1 From  N2 X, N2 Y)
           , N4 (n) As (Select  ROW_NUMBER() Over (Order By X.n) From   N3 X, N3 Y)
        Insert Into @DeletedRecords
        Select  D.RowLogContents, D.AllocUnitID, D.[Transaction ID], D.FixedLengthData, D.TotalNoOfCols
              , D.NullBitMapLength, D.NullBytes, D.TotalNoofVarCols, D.ColumnOffsetArray, D.VarColumnStart, D.[Slot ID]
                ---Get the Null value against each column (1 means null zero means not null)
              , NullBitMap = (REPLACE(
                                  STUFF(
                                  (Select       ','
                                                + (Case When ID = 0 Then
                                                            CONVERT(NVarchar(1), (SUBSTRING(C.NullBytes, Nums.n, 1) % 2))
                                                        Else
                                                            CONVERT(
                                                                NVarchar(1)
                                                          , ((SUBSTRING(C.NullBytes, Nums.n, 1) / Bitvalue) % 2)) End)  --as [nullBitMap]
                                   From         N4 Nums
                                                Join RowData C On
                                                     Nums.n <= C.NullBitMapLength
                                                Cross Join @bitTable
                                   Where        C.RowLogContents = D.RowLogContents
                                   Order By     RowLogContents, n Asc
                                  For Xml Path('')), 1, 1, ''), ',', ''))
        From    RowData D

        If (Select  COUNT(*)From @DeletedRecords) = 0 Begin
            Raiserror('There is no data in the log as per the search criteria', 16, 1)

            Return
        End

        Declare @ColumnNameAndData Table ([Row ID] int
                                        , Rowlogcontents Varbinary(Max)
                                        , NAME sysname
                                        , nullbit smallint
                                        , leaf_offset smallint
                                        , length smallint
                                        , system_type_id tinyint
                                        , bitpos tinyint
                                        , xprec tinyint
                                        , xscale tinyint
                                        , is_null int
                                        , [Column value Size] int
                                        , [Column Length] int
                                        , hex_Value Varbinary(Max)
                                        , [Slot ID] int
                                        , [Update] int)

        --Create common table expression and join it with the rowdata table
        -- to get each column details
        /*This part is for variable data columns*/
        --@RowLogContents, 
        --(col.columnOffValue - col.columnLength) + 1,
        --col.columnLength
        --)
        Insert Into @ColumnNameAndData
        Select  A.[Row ID], A.RowLogContents, name, cols.leaf_null_bit As nullbit, cols.leaf_offset
              , ISNULL(length, cols.max_length) As length, cols.system_type_id, cols.leaf_bit_position As bitpos
              , ISNULL(xprec, cols.precision) As xprec, ISNULL(xscale, cols.scale) As xscale
              , SUBSTRING(A.NullBitMap, cols.leaf_null_bit, 1) As is_null
              , (Case When cols.leaf_offset < 1 And SUBSTRING(A.NullBitMap, cols.leaf_null_bit, 1) = 0 Then
              ( Case When CONVERT(
                              Int
                              , CONVERT(
                                BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) > 30000 Then
                         CONVERT(
                             Int
                             , CONVERT(
                               BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2))))
                         - POWER(2, 15)
                     Else
                         CONVERT(
                             Int
                             , CONVERT(
                               BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) End) End) As [Column value Size]
              , (Case When cols.leaf_offset < 1 And  SUBSTRING(A.NullBitMap, cols.leaf_null_bit, 1) = 0 Then
              ( Case When CONVERT(
                              Int
                              , CONVERT(
                                BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) > 30000
                          And ISNULL(
                                  NULLIF(
                                  CONVERT(
                                  Int
                                  , CONVERT(
                                    BINARY(2)
                                    , REVERSE(
                                      SUBSTRING(A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2)))), 0)
                                  , A.VarColumnStart) < 30000 Then
              ( Case When cols.system_type_id In (35, 34, 99) Then 16 Else 24 End)
                     When CONVERT(
                              Int
                              , CONVERT(
                                BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) > 30000
                          And ISNULL(
                                  NULLIF(
                                  CONVERT(
                                  Int
                                  , CONVERT(
                                    BINARY(2)
                                    , REVERSE(
                                      SUBSTRING(A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2)))), 0)
                                  , A.VarColumnStart) > 30000 Then
              ( Case When cols.system_type_id In (35, 34, 99) Then 16 Else 24 End) --24 
                     When CONVERT(
                              Int
                              , CONVERT(
                                BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) < 30000
                          And ISNULL(
                                  NULLIF(
                                  CONVERT(
                                  Int
                                  , CONVERT(
                                    BINARY(2)
                                    , REVERSE(
                                      SUBSTRING(A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2)))), 0)
                                  , A.VarColumnStart) < 30000 Then
              ( CONVERT(
                    Int
                    , CONVERT(BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2))))
                - ISNULL(
                      NULLIF(
                      CONVERT(
                      Int
                      , CONVERT(
                        BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                      , 0), A.VarColumnStart))
                     When CONVERT(
                              Int
                              , CONVERT(
                                BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) < 30000
                          And ISNULL(
                                  NULLIF(
                                  CONVERT(
                                  Int
                                  , CONVERT(
                                    BINARY(2)
                                    , REVERSE(
                                      SUBSTRING(A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2)))), 0)
                                  , A.VarColumnStart) > 30000 Then
                         POWER(2, 15)
                         + CONVERT(
                               Int
                               , CONVERT(
                                 BINARY(2), REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2))))
                         - ISNULL(
                               NULLIF(
                               CONVERT(
                               Int
                               , CONVERT(
                                 BINARY(2)
                                 , REVERSE(SUBSTRING(A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                               , 0), A.VarColumnStart) End) End) As [Column Length]
              , (Case When SUBSTRING(A.NullBitMap, cols.leaf_null_bit, 1) = 1 Then Null
                      Else
                          SUBSTRING(
                              A.RowLogContents
                            , ((Case When CONVERT(
                                              Int
                                              , CONVERT(
                                                BINARY(2)
                                                , REVERSE(
                                                  SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) > 30000 Then
                                         CONVERT(
                                             Int
                                             , CONVERT(
                                               BINARY(2)
                                               , REVERSE(
                                                 SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2))))
                                         - POWER(2, 15)
                                     Else
                                         CONVERT(
                                             Int
                                             , CONVERT(
                                               BINARY(2)
                                               , REVERSE(
                                                 SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) End)
                               - (Case When CONVERT(
                                                Int
                                                , CONVERT(
                                                  BINARY(2)
                                                  , REVERSE(
                                                    SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) > 30000
                                            And   ISNULL(
                                                      NULLIF(
                                                      CONVERT(
                                                      Int
                                                      , CONVERT(
                                                        BINARY(2)
                                                        , REVERSE(
                                                          SUBSTRING(
                                                          A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1
                                                          , 2)))), 0), A.VarColumnStart) < 30000 Then
                            (Case When cols.system_type_id In (35, 34, 99) Then 16 Else 24 End) --24 
                                       When CONVERT(
                                                Int
                                                , CONVERT(
                                                  BINARY(2)
                                                  , REVERSE(
                                                    SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) > 30000
                                            And   ISNULL(
                                                      NULLIF(
                                                      CONVERT(
                                                      Int
                                                      , CONVERT(
                                                        BINARY(2)
                                                        , REVERSE(
                                                          SUBSTRING(
                                                          A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1
                                                          , 2)))), 0), A.VarColumnStart) > 30000 Then
                            (Case When cols.system_type_id In (35, 34, 99) Then 16 Else 24 End) --24 
                                       When CONVERT(
                                                Int
                                                , CONVERT(
                                                  BINARY(2)
                                                  , REVERSE(
                                                    SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) < 30000
                                            And   ISNULL(
                                                      NULLIF(
                                                      CONVERT(
                                                      Int
                                                      , CONVERT(
                                                        BINARY(2)
                                                        , REVERSE(
                                                          SUBSTRING(
                                                          A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1
                                                          , 2)))), 0), A.VarColumnStart) < 30000 Then
                                           CONVERT(
                                               Int
                                               , CONVERT(
                                                 BINARY(2)
                                                 , REVERSE(
                                                   SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2))))
                                           - ISNULL(
                                                 NULLIF(
                                                 CONVERT(
                                                 Int
                                                 , CONVERT(
                                                   BINARY(2)
                                                   , REVERSE(
                                                     SUBSTRING(
                                                     A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                                                 , 0), A.VarColumnStart)
                                       When CONVERT(
                                                Int
                                                , CONVERT(
                                                  BINARY(2)
                                                  , REVERSE(
                                                    SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) < 30000
                                            And   ISNULL(
                                                      NULLIF(
                                                      CONVERT(
                                                      Int
                                                      , CONVERT(
                                                        BINARY(2)
                                                        , REVERSE(
                                                          SUBSTRING(
                                                          A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1
                                                          , 2)))), 0), A.VarColumnStart) > 30000 Then
                                           POWER(2, 15)
                                           + CONVERT(
                                                 Int
                                                 , CONVERT(
                                                   BINARY(2)
                                                   , REVERSE(
                                                     SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2))))
                                           - ISNULL(
                                                 NULLIF(
                                                 CONVERT(
                                                 Int
                                                 , CONVERT(
                                                   BINARY(2)
                                                   , REVERSE(
                                                     SUBSTRING(
                                                     A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                                                 , 0), A.VarColumnStart) End)) + 1
                            , (Case When CONVERT(
                                             Int
                                             , CONVERT(
                                               BINARY(2)
                                               , REVERSE(
                                                 SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) > 30000
                                         And   ISNULL(
                                                   NULLIF(
                                                   CONVERT(
                                                   Int
                                                   , CONVERT(
                                                     BINARY(2)
                                                     , REVERSE(
                                                       SUBSTRING(
                                                       A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                                                   , 0), A.VarColumnStart) < 30000 Then
                            (Case When cols.system_type_id In (35, 34, 99) Then 16 Else 24 End) --24 
                                    When CONVERT(
                                             Int
                                             , CONVERT(
                                               BINARY(2)
                                               , REVERSE(
                                                 SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) > 30000
                                         And   ISNULL(
                                                   NULLIF(
                                                   CONVERT(
                                                   Int
                                                   , CONVERT(
                                                     BINARY(2)
                                                     , REVERSE(
                                                       SUBSTRING(
                                                       A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                                                   , 0), A.VarColumnStart) > 30000 Then
                            (Case When cols.system_type_id In (35, 34, 99) Then 16 Else 24 End) --24 
                                    When CONVERT(
                                             Int
                                             , CONVERT(
                                               BINARY(2)
                                               , REVERSE(
                                                 SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) < 30000
                                         And   ISNULL(
                                                   NULLIF(
                                                   CONVERT(
                                                   Int
                                                   , CONVERT(
                                                     BINARY(2)
                                                     , REVERSE(
                                                       SUBSTRING(
                                                       A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                                                   , 0), A.VarColumnStart) < 30000 Then
                                        ABS(CONVERT(
                                                Int
                                                , CONVERT(
                                                  BINARY(2)
                                                  , REVERSE(
                                                    SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2))))
                                            - ISNULL(
                                                  NULLIF(
                                                  CONVERT(
                                                  Int
                                                  , CONVERT(
                                                    BINARY(2)
                                                    , REVERSE(
                                                      SUBSTRING(
                                                      A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                                                  , 0), A.VarColumnStart))
                                    When CONVERT(
                                             Int
                                             , CONVERT(
                                               BINARY(2)
                                               , REVERSE(
                                                 SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2)))) < 30000
                                         And   ISNULL(
                                                   NULLIF(
                                                   CONVERT(
                                                   Int
                                                   , CONVERT(
                                                     BINARY(2)
                                                     , REVERSE(
                                                       SUBSTRING(
                                                       A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                                                   , 0), A.VarColumnStart) > 30000 Then
                                        POWER(2, 15)
                                        + CONVERT(
                                              Int
                                              , CONVERT(
                                                BINARY(2)
                                                , REVERSE(
                                                  SUBSTRING(A.ColumnOffsetArray, (2 * cols.leaf_offset * -1) - 1, 2))))
                                        - ISNULL(
                                              NULLIF(
                                              CONVERT(
                                              Int
                                              , CONVERT(
                                                BINARY(2)
                                                , REVERSE(
                                                  SUBSTRING(
                                                  A.ColumnOffsetArray, (2 * ((cols.leaf_offset * -1) - 1)) - 1, 2))))
                                              , 0), A.VarColumnStart) End)) End) As hex_Value, A.[Slot ID], 0
        From    @DeletedRecords A
                Inner Join sys.allocation_units allocunits On
                           A.AllocUnitID = allocunits.allocation_unit_id
                Inner Join sys.partitions partitions On
                           (allocunits.type In (1, 3) And  partitions.hobt_id = allocunits.container_id)
                           Or (allocunits.type = 2 And   partitions.partition_id = allocunits.container_id)
                Inner Join sys.system_internals_partition_columns cols On
                           cols.partition_id = partitions.partition_id
                Left Outer Join sys.syscolumns On
                                id = partitions.object_id And  colid = cols.partition_column_id
        Where   cols.leaf_offset < 0
        Union
        /*This part is for fixed data columns*/
        Select  A.[Row ID], A.RowLogContents, name, cols.leaf_null_bit As nullbit, cols.leaf_offset
              , ISNULL(length, cols.max_length) As length, cols.system_type_id, cols.leaf_bit_position As bitpos
              , ISNULL(xprec, cols.precision) As xprec, ISNULL(xscale, cols.scale) As xscale
              , SUBSTRING(A.NullBitMap, cols.leaf_null_bit, 1) As is_null
              , (Select Top 1
                        ISNULL(SUM(Case When C.leaf_offset > 1 Then C.max_length Else 0 End), 0)
                 From   sys.system_internals_partition_columns C
                 Where  cols.partition_id = C.partition_id And  C.leaf_null_bit < cols.leaf_null_bit) + 5 As [Column value Size]
              , length As [Column Length]
              , Case When SUBSTRING(A.NullBitMap, cols.leaf_null_bit, 1) = 1 Then Null
                     Else
                         SUBSTRING(
                             A.RowLogContents
                           , (Select    Top 1
                                        ISNULL(
                                            SUM(
                                      Case When C.leaf_offset > 1 And  C.leaf_bit_position = 0 Then C.max_length Else 0 End)
                                      , 0)
                              From      sys.system_internals_partition_columns C
                              Where     cols.partition_id = C.partition_id And  C.leaf_null_bit < cols.leaf_null_bit) + 5
                           , length) End As hex_Value, A.[Slot ID], 0
        From    @DeletedRecords A
                Inner Join sys.allocation_units allocunits On
                           A.AllocUnitID = allocunits.allocation_unit_id
                Inner Join sys.partitions partitions On
                           (allocunits.type In (1, 3) And  partitions.hobt_id = allocunits.container_id)
                           Or (allocunits.type = 2 And   partitions.partition_id = allocunits.container_id)
                Inner Join sys.system_internals_partition_columns cols On
                           cols.partition_id = partitions.partition_id
                Left Outer Join sys.syscolumns On
                                id = partitions.object_id And  colid = cols.partition_column_id
        Where   cols.leaf_offset > 0
        Order By    nullbit

        Declare @BitColumnByte As int

        Select  @BitColumnByte = CONVERT(Int, CEILING(COUNT(*) / 8.0))From  @ColumnNameAndData Where system_type_id = 104;

        With N1 (n) As (Select  1 Union All Select  1), N2 (n) As (Select   1 From  N1 X, N1 Y)
           , N3 (n) As (Select  1 From  N2 X, N2 Y)
           , N4 (n) As (Select  ROW_NUMBER() Over (Order By X.n) From   N3 X, N3 Y)
           , CTE As (
            Select  D.Rowlogcontents, D.nullbit
                  , BitMap = CONVERT(
                                 Varbinary(1)
                               , CONVERT(
                                     int
                                   , SUBSTRING(
                                         (REPLACE(
                                              STUFF(
                                              (Select   ','
                                                        + (Case When ID = 0 Then
                                                                    CONVERT(
                                                                        NVarchar(1)
                                                                        , (SUBSTRING(C.hex_Value, Nums.n, 1) % 2))
                                                                Else
                                                                    CONVERT(
                                                                        NVarchar(1)
                                                                        , ((SUBSTRING(C.hex_Value, Nums.n, 1)
                                                                            / Bitvalue) % 2)) End)  --as [nullBitMap]
                                               From     N4 Nums
                                                        Join @ColumnNameAndData C On
                                                             Nums.n <= @BitColumnByte
                                                             And   C.system_type_id = 104
                                                             And  C.bitpos = 0
                                                        Cross Join @bitTable
                                               Where    C.Rowlogcontents = D.Rowlogcontents
                                               Order By Rowlogcontents, n Asc
                                              For Xml Path('')), 1, 1, ''), ',', '')), D.bitpos + 1, 1)))
            From    @ColumnNameAndData D
            Where   D.system_type_id = 104
        )
        Update  A
        Set     A.hex_Value = BitMap
        From    @ColumnNameAndData A
                Inner Join CTE B On
                           A.Rowlogcontents = B.Rowlogcontents And A.nullbit = B.nullbit

        /**************Check for BLOB DATA TYPES******************************/
        Declare @Fileid Int
        Declare @Pageid Int
        Declare @Slotid Int
        Declare @CurrentLSN Int
        Declare @LinkID Int
        Declare @Context Varchar(50)
        Declare @ConsolidatedPageID Varchar(Max)
        Declare @LCX_TEXT_MIX VARBINARY(Max)

        Declare @temppagedata Table (ParentObject sysname, Object sysname, Field sysname, Value sysname)

        Declare @pagedata Table ([Page ID] sysname, [File IDS] int, [Page IDS] int, AllocUnitId bigint, ParentObject sysname, Object sysname, Field sysname, Value sysname)

        Declare @ModifiedRawData Table (ID Int Identity(1, 1)
                                      , [PAGE ID] Varchar(Max)
                                      , [FILE IDS] Int
                                      , [PAGE IDS] Int
                                      , [Slot ID] Int
                                      , AllocUnitId BIGINT
                                      , [RowLog Contents 0_var] Varchar(Max)
                                      , [RowLog Length] Varchar(50)
                                      , [RowLog Len] Int
                                      , [RowLog Contents 0] VARBINARY(Max)
                                      , [Link ID] Int
                                            Default (0)
                                      , [Update] Int)

        Declare Page_Data_Cursor Cursor For
        /*We need to filter LOP_MODIFY_ROW,LOP_MODIFY_COLUMNS from log for deleted records of BLOB data type& Get its Slot No, Page ID & AllocUnit ID*/
        Select      LTRIM(RTRIM(REPLACE(Description, 'Deallocated', ''))) As [PAGE ID], [Slot ID], AllocUnitId
                  , Null As [RowLog Contents 0], Null As [RowLog Contents 0], Context
        From        sys.fn_dblog(Null, Null)
        Where       AllocUnitId In (Select  allocunits.allocation_unit_id
                                    From    sys.allocation_units allocunits
                                            Inner Join sys.partitions partitions On
                                                       (allocunits.type In (1, 3)
                                                 And  partitions.hobt_id = allocunits.container_id)
                                                       Or (allocunits.type = 2
                                                    And   partitions.partition_id = allocunits.container_id)
                                    Where   partitions.object_id = OBJECT_ID('' + @SchemaName_n_TableName + ''))
                    And Operation In ('LOP_MODIFY_ROW')
                    And Context In ('LCX_PFS')
                    And Description Like '%Deallocated%'
                    /*Use this subquery to filter the date*/
                    And [Transaction ID] In (Select Distinct
                                                    [Transaction ID]
                                             From   sys.fn_dblog(Null, Null)
                                             Where  Context In ('LCX_NULL')
                                                    And Operation In ('LOP_BEGIN_XACT')
                                                    And [Transaction Name] = 'DELETE'
                                                    And   CONVERT(NVarchar(11), [Begin Time])
                                                    Between @Date_From And @Date_To)
        Group By    Description, [Slot ID], AllocUnitId, Context
        Union
        Select  [Page ID], [Slot ID], AllocUnitId
              , SUBSTRING([RowLog Contents 0], 15, LEN([RowLog Contents 0])) As [RowLog Contents 0]
              , CONVERT(Int, SUBSTRING([RowLog Contents 0], 7, 2)), Context --,CAST(RIGHT([Current LSN],4) AS INT) AS [Current LSN]
        From    sys.fn_dblog(Null, Null)
        Where   AllocUnitId In (Select  allocunits.allocation_unit_id
                                From    sys.allocation_units allocunits
                                        Inner Join sys.partitions partitions On
                                                   (allocunits.type In (1, 3)
                                                 And  partitions.hobt_id = allocunits.container_id)
                                                   Or (allocunits.type = 2
                                                    And   partitions.partition_id = allocunits.container_id)
                                Where   partitions.object_id = OBJECT_ID('' + @SchemaName_n_TableName + ''))
                And Context In ('LCX_TEXT_MIX')
                And Operation In ('LOP_DELETE_ROWS')
                /*Use this subquery to filter the date*/
                And [Transaction ID] In (Select Distinct
                                                [Transaction ID]
                                         From   sys.fn_dblog(Null, Null)
                                         Where  Context In ('LCX_NULL')
                                                And Operation In ('LOP_BEGIN_XACT')
                                                And [Transaction Name] = 'DELETE'
                                                And   CONVERT(NVarchar(11), [Begin Time])
                                                Between @Date_From And @Date_To)

        /****************************************/
        Open Page_Data_Cursor

        Fetch Next From Page_Data_Cursor
        Into @ConsolidatedPageID, @Slotid, @AllocUnitID, @LCX_TEXT_MIX, @LinkID, @Context

        While @@FETCH_STATUS = 0 Begin
            Declare @hex_pageid As Varchar(Max)

            /*Page ID contains File Number and page number It looks like 0001:00000130.
              In this example 0001 is file Number &  00000130 is Page Number & These numbers are in Hex format*/
            Set @Fileid = SUBSTRING(@ConsolidatedPageID, 0, CHARINDEX(':', @ConsolidatedPageID)) -- Seperate File ID from Page ID
            Set @hex_pageid = '0x'
                              + SUBSTRING(
                                    @ConsolidatedPageID, CHARINDEX(':', @ConsolidatedPageID) + 1
                                    , LEN(@ConsolidatedPageID)) ---Seperate the page ID

            Select  @Pageid = CONVERT(
                                  Int
                                  , CAST('' As Xml).value(
                                                    'xs:hexBinary(substring(sql:variable("@hex_pageid"),sql:column("t.pos")) )'
                                                    , 'varbinary(max)'))    -- Convert Page ID from hex to integer
            From    (Select Case SUBSTRING(@hex_pageid, 1, 2) When '0x' Then 3 Else 0 End) t(pos)

            If @Context = 'LCX_PFS' Begin
                Delete @temppagedata

                Insert Into @temppagedata
                Exec ('DBCC PAGE(' + @Database_Name + ', ' + @Fileid + ', ' + @Pageid + ', 1) with tableresults,no_infomsgs;');

                Insert Into @pagedata
                Select  @ConsolidatedPageID, @Fileid, @Pageid, @AllocUnitID, ParentObject, Object, Field, Value From @temppagedata
            End
            Else If @Context = 'LCX_TEXT_MIX' Begin
                Insert Into @ModifiedRawData
                Select  @ConsolidatedPageID, @Fileid, @Pageid, @Slotid, @AllocUnitID, Null, 0
                      , CONVERT(Int, CONVERT(VARBINARY, REVERSE(SUBSTRING(@LCX_TEXT_MIX, 11, 2)))), @LCX_TEXT_MIX
                      , @LinkID, 0
            End

            Fetch Next From Page_Data_Cursor
            Into @ConsolidatedPageID, @Slotid, @AllocUnitID, @LCX_TEXT_MIX, @LinkID, @Context
        End

        Close Page_Data_Cursor
        Deallocate Page_Data_Cursor

        Declare @Newhexstring Varchar(Max);

        --The data is in multiple rows in the page, so we need to convert it into one row as a single hex value.
        --This hex value is in string format
        Insert Into @ModifiedRawData ([PAGE ID], [FILE IDS], [PAGE IDS], [Slot ID], AllocUnitId
                                      , [RowLog Contents 0_var], [RowLog Length])
        Select      B.[Page ID], B.[File IDS], B.[Page IDS]
                  , SUBSTRING(
                        B.ParentObject, CHARINDEX('Slot', B.ParentObject) + 4
                    , (CHARINDEX('Offset', B.ParentObject) - (CHARINDEX('Slot', B.ParentObject) + 4)) - 2) As [Slot ID]
                  , B.AllocUnitId
                  , SUBSTRING(
                    (Select     REPLACE(
                                    STUFF(
                                    (Select     REPLACE(
                                                    SUBSTRING(
                                            C.Value, CHARINDEX(':', C.Value) + 1
                                            , CHARINDEX('†', C.Value) - CHARINDEX(':', C.Value)), '†', '')
                                     From       @pagedata C
                                     Where      B.[Page ID] = C.[Page ID]
                                                And  SUBSTRING(
                                                         B.ParentObject, CHARINDEX('Slot', B.ParentObject) + 4
                                              , (CHARINDEX('Offset', B.ParentObject)
                                                 - (CHARINDEX('Slot', B.ParentObject) + 4))) = SUBSTRING(
                                                                                                   C.ParentObject
                                                                                                   , CHARINDEX(
                                                                                                     'Slot'
                                                                                                     , C.ParentObject)
                                                                                                     + 4
                                                                                                   , (CHARINDEX(
                                                                                                      'Offset'
                                                                                                      , C.ParentObject)
                                                                                                      - (CHARINDEX(
                                                                                                         'Slot'
                                                                                                         , C.ParentObject)
                                                                                                         + 4)))
                                                And   C.Object Like '%Memory Dump%'
                                     Order By   '0x' + LEFT(C.Value, CHARINDEX(':', C.Value) - 1)
                                    For Xml Path('')), 1, 1, ''), ' ', '')), 1, 20000) As Value
                  , SUBSTRING(
                    (Select '0x'
                            + REPLACE(
                                  STUFF(
                                  (Select   REPLACE(
                                                SUBSTRING(
                                            C.Value, CHARINDEX(':', C.Value) + 1
                                            , CHARINDEX('†', C.Value) - CHARINDEX(':', C.Value)), '†', '')
                                   From     @pagedata C
                                   Where    B.[Page ID] = C.[Page ID]
                                            And  SUBSTRING(
                                                     B.ParentObject, CHARINDEX('Slot', B.ParentObject) + 4
                                              , (CHARINDEX('Offset', B.ParentObject)
                                                 - (CHARINDEX('Slot', B.ParentObject) + 4))) = SUBSTRING(
                                                                                                   C.ParentObject
                                                                                                   , CHARINDEX(
                                                                                                     'Slot'
                                                                                                     , C.ParentObject)
                                                                                                     + 4
                                                                                                   , (CHARINDEX(
                                                                                                      'Offset'
                                                                                                      , C.ParentObject)
                                                                                                      - (CHARINDEX(
                                                                                                         'Slot'
                                                                                                         , C.ParentObject)
                                                                                                         + 4)))
                                            And   C.Object Like '%Memory Dump%'
                                   Order By '0x' + LEFT(C.Value, CHARINDEX(':', C.Value) - 1)
                                  For Xml Path('')), 1, 1, ''), ' ', '')), 7, 4) As Length
        From        @pagedata B
        Where       B.Object Like '%Memory Dump%'
        Group By    B.[Page ID], B.[File IDS], B.[Page IDS], B.ParentObject, B.AllocUnitId  --,[Current LSN]
        Order By    [Slot ID]

        Update  @ModifiedRawData
        Set     [RowLog Len] = CONVERT(
                                   VARBINARY(8000)
                               , REVERSE(
                                 CAST('' As Xml).value(
                                                 'xs:hexBinary(substring(sql:column("[RowLog Length]"),0))'
                                                 , 'varbinary(Max)')))
        From    @ModifiedRawData
        Where   [Link ID] = 0

        Update  @ModifiedRawData
        Set     [RowLog Contents 0] = CAST('' As Xml).value(
                                                          'xs:hexBinary(substring(sql:column("[RowLog Contents 0_var]"),0))'
                                                      , 'varbinary(Max)')
        From    @ModifiedRawData
        Where   [Link ID] = 0

        Update  B
        Set     B.[RowLog Contents 0] = (Case When A.[RowLog Contents 0] Is Not Null And C.[RowLog Contents 0] Is Not Null Then
                                                  A.[RowLog Contents 0] + C.[RowLog Contents 0]
                                              When A.[RowLog Contents 0] Is Null And C.[RowLog Contents 0] Is Not Null Then
                                                  C.[RowLog Contents 0]
                                              When A.[RowLog Contents 0] Is Not Null And C.[RowLog Contents 0] Is Null Then
                                                  A.[RowLog Contents 0] End), B.[Update] = ISNULL(B.[Update], 0) + 1
        From    @ModifiedRawData B
                Left Join @ModifiedRawData A On
                          A.[PAGE IDS] = CONVERT(
                                             int
                                          , CONVERT(
                                            Varbinary(Max), REVERSE(SUBSTRING(B.[RowLog Contents 0], 15 + 14, 2))))
                          And  A.[FILE IDS] = CONVERT(
                                                  int
                                               , CONVERT(
                                                 Varbinary(Max), REVERSE(SUBSTRING(B.[RowLog Contents 0], 19 + 14, 2))))
                          And A.[Link ID] = B.[Link ID]
                Left Join @ModifiedRawData C On
                          C.[PAGE IDS] = CONVERT(
                                             int
                                          , CONVERT(
                                            Varbinary(Max), REVERSE(SUBSTRING(B.[RowLog Contents 0], 27 + 14, 2))))
                          And  C.[FILE IDS] = CONVERT(
                                                  int
                                               , CONVERT(
                                                 Varbinary(Max), REVERSE(SUBSTRING(B.[RowLog Contents 0], 31 + 14, 2))))
                          And C.[Link ID] = B.[Link ID]
        Where   (A.[RowLog Contents 0] Is Not Null Or   C.[RowLog Contents 0] Is Not Null)

        Update  B
        Set     B.[RowLog Contents 0] = (Case When A.[RowLog Contents 0] Is Not Null And C.[RowLog Contents 0] Is Not Null Then
                                                  A.[RowLog Contents 0] + C.[RowLog Contents 0]
                                              When A.[RowLog Contents 0] Is Null And C.[RowLog Contents 0] Is Not Null Then
                                                  C.[RowLog Contents 0]
                                              When A.[RowLog Contents 0] Is Not Null And C.[RowLog Contents 0] Is Null Then
                                                  A.[RowLog Contents 0] End)
        --,B.[Update]=ISNULL(B.[Update],0)+1
        From    @ModifiedRawData B
                Left Join @ModifiedRawData A On
                          A.[PAGE IDS] = CONVERT(
                                             int
                                          , CONVERT(
                                            Varbinary(Max), REVERSE(SUBSTRING(B.[RowLog Contents 0], 15 + 14, 2))))
                          And  A.[FILE IDS] = CONVERT(
                                                  int
                                               , CONVERT(
                                                 Varbinary(Max), REVERSE(SUBSTRING(B.[RowLog Contents 0], 19 + 14, 2))))
                          And A.[Link ID] <> B.[Link ID]
                          And  B.[Update] = 0
                Left Join @ModifiedRawData C On
                          C.[PAGE IDS] = CONVERT(
                                             int
                                          , CONVERT(
                                            Varbinary(Max), REVERSE(SUBSTRING(B.[RowLog Contents 0], 27 + 14, 2))))
                          And  C.[FILE IDS] = CONVERT(
                                                  int
                                               , CONVERT(
                                                 Varbinary(Max), REVERSE(SUBSTRING(B.[RowLog Contents 0], 31 + 14, 2))))
                          And C.[Link ID] <> B.[Link ID]
                          And  B.[Update] = 0
        Where   (A.[RowLog Contents 0] Is Not Null Or   C.[RowLog Contents 0] Is Not Null)

        Update  @ModifiedRawData
        Set     [RowLog Contents 0] = (Case When [RowLog Len] >= 8000 Then SUBSTRING([RowLog Contents 0], 15, [RowLog Len])
                                            When [RowLog Len] < 8000 Then
                                                SUBSTRING(
                                                    [RowLog Contents 0], 15 + 6
                                                , CONVERT(
                                                  int
                                                  , CONVERT(
                                                    Varbinary(Max), REVERSE(SUBSTRING([RowLog Contents 0], 15, 6))))) End)
        From    @ModifiedRawData
        Where   [Link ID] = 0

        Update  @ColumnNameAndData
        Set     hex_Value = [RowLog Contents 0]
        --,A.[Update]=A.[Update]+1
        From    @ColumnNameAndData A
                Inner Join @ModifiedRawData B On
                           CONVERT(int, CONVERT(Varbinary(Max), REVERSE(SUBSTRING(A.hex_Value, 17, 4)))) = B.[PAGE IDS]
                           And CONVERT(int, SUBSTRING(A.hex_Value, 9, 2)) = B.[Link ID]
        Where   A.system_type_id In (99, 167, 175, 231, 239, 241, 165, 98) And  B.[Link ID] <> 0

        Update  @ColumnNameAndData
        Set     hex_Value = (Case When B.[RowLog Contents 0] Is Not Null And C.[RowLog Contents 0] Is Not Null Then
                                      B.[RowLog Contents 0] + C.[RowLog Contents 0]
                                  When B.[RowLog Contents 0] Is Null And C.[RowLog Contents 0] Is Not Null Then
                                      C.[RowLog Contents 0]
                                  When B.[RowLog Contents 0] Is Not Null And C.[RowLog Contents 0] Is Null Then
                                      B.[RowLog Contents 0] End)
        --,A.[Update]=A.[Update]+1
        From    @ColumnNameAndData A
                Left Join @ModifiedRawData B On
                          CONVERT(int, CONVERT(Varbinary(Max), REVERSE(SUBSTRING(A.hex_Value, 5, 4)))) = B.[PAGE IDS]
                          And  B.[Link ID] = 0
                Left Join @ModifiedRawData C On
                          CONVERT(int, CONVERT(Varbinary(Max), REVERSE(SUBSTRING(A.hex_Value, 17, 4)))) = C.[PAGE IDS]
                          And C.[Link ID] = 0
        Where   A.system_type_id In (99, 167, 175, 231, 239, 241, 165, 98)
                And  (B.[RowLog Contents 0] Is Not Null Or   C.[RowLog Contents 0] Is Not Null)

        Update  @ColumnNameAndData
        Set     hex_Value = [RowLog Contents 0]
        --,A.[Update]=A.[Update]+1
        From    @ColumnNameAndData A
                Inner Join @ModifiedRawData B On
                           CONVERT(int, CONVERT(Varbinary(Max), REVERSE(SUBSTRING(A.hex_Value, 9, 4)))) = B.[PAGE IDS]
                           And CONVERT(int, SUBSTRING(A.hex_Value, 3, 2)) = B.[Link ID]
        Where   A.system_type_id In (35, 34, 99) And B.[Link ID] <> 0

        Update  @ColumnNameAndData
        Set     hex_Value = [RowLog Contents 0]
        --,A.[Update]=A.[Update]+10
        From    @ColumnNameAndData A
                Inner Join @ModifiedRawData B On
                           CONVERT(int, CONVERT(Varbinary(Max), REVERSE(SUBSTRING(A.hex_Value, 9, 4)))) = B.[PAGE IDS]
        Where   A.system_type_id In (35, 34, 99) And B.[Link ID] = 0

        Update  @ColumnNameAndData
        Set     hex_Value = [RowLog Contents 0]
        --,A.[Update]=A.[Update]+1
        From    @ColumnNameAndData A
                Inner Join @ModifiedRawData B On
                           CONVERT(int, CONVERT(Varbinary(Max), REVERSE(SUBSTRING(A.hex_Value, 15, 4)))) = B.[PAGE IDS]
        Where   A.system_type_id In (35, 34, 99) And B.[Link ID] = 0

        Update  @ColumnNameAndData
        Set     hex_Value = 0xFFFE + SUBSTRING(hex_Value, 9, LEN(hex_Value))
        --,[Update]=[Update]+1
        Where   system_type_id = 241

        Create Table #temp_Data (FieldName Varchar(Max), FieldValue NVarchar(Max), Rowlogcontents VARBINARY(8000), [Row ID] int)

        Insert Into #temp_Data
        Select      NAME
                  , Case When system_type_id In (231, 239) Then LTRIM(RTRIM(CONVERT(NVarchar(Max), hex_Value)))           --NVARCHAR ,NCHAR
                         When system_type_id In (167, 175) Then LTRIM(RTRIM(CONVERT(Varchar(Max), hex_Value)))            --VARCHAR,CHAR
                         When system_type_id In (35) Then LTRIM(RTRIM(CONVERT(Varchar(Max), hex_Value)))                  --Text
                         When system_type_id In (99) Then LTRIM(RTRIM(CONVERT(NVarchar(Max), hex_Value)))                 --nText 
                         When system_type_id = 48 Then
                             CONVERT(Varchar(Max), CONVERT(TINYINT, CONVERT(BINARY(1), REVERSE(hex_Value))))              --TINY INTEGER
                         When system_type_id = 52 Then
                             CONVERT(Varchar(Max), CONVERT(SmallInt, CONVERT(BINARY(2), REVERSE(hex_Value))))             --SMALL INTEGER
                         When system_type_id = 56 Then
                             CONVERT(Varchar(Max), CONVERT(Int, CONVERT(BINARY(4), REVERSE(hex_Value))))                  -- INTEGER
                         When system_type_id = 127 Then
                             CONVERT(Varchar(Max), CONVERT(BIGINT, CONVERT(BINARY(8), REVERSE(hex_Value))))               -- BIG INTEGER
                         When system_type_id = 61 Then
                             CONVERT(Varchar(Max), CONVERT(DATETIME, CONVERT(VARBINARY(8000), REVERSE(hex_Value))), 100)  --DATETIME
                         When system_type_id = 58 Then
                             CONVERT(
                                 Varchar(Max), CONVERT(SMALLDATETIME, CONVERT(VARBINARY(8000), REVERSE(hex_Value))), 100) --SMALL DATETIME
                         When system_type_id = 108 Then
                             CONVERT(
                                 Varchar(Max)
                               , CONVERT(
                                     NUMERIC(38, 20)
                                 , CONVERT(VARBINARY, CONVERT(VARBINARY(1), xprec) + CONVERT(VARBINARY(1), xscale))
                                   + CONVERT(VARBINARY(1), 0) + hex_Value))                                               --- NUMERIC
                         When system_type_id = 106 Then
                             CONVERT(
                                 Varchar(Max)
                               , CONVERT(
                                     DECIMAL(38, 20)
                                 , CONVERT(VARBINARY, CONVERT(VARBINARY(1), xprec) + CONVERT(VARBINARY(1), xscale))
                                   + CONVERT(VARBINARY(1), 0) + hex_Value))                                               --- DECIMAL
                         When system_type_id In (60, 122) Then
                             CONVERT(Varchar(Max), CONVERT(Money, CONVERT(VARBINARY(8000), REVERSE(hex_Value))), 2)       --MONEY,SMALLMONEY
                         When system_type_id = 104 Then
                             CONVERT(Varchar(Max), CONVERT(BIT, CONVERT(BINARY(1), hex_Value) % 2))                       -- BIT
                         When system_type_id = 62 Then
                             RTRIM(
                                 LTRIM(
                                     STR(
                                         CONVERT(
                                             Float
                                           , SIGN(CAST(CONVERT(VARBINARY(8000), REVERSE(hex_Value)) As BIGINT))
                                             * (1.0
                                            + (CAST(CONVERT(VARBINARY(8000), REVERSE(hex_Value)) As BIGINT)
                                               & 0x000FFFFFFFFFFFFF) * POWER(CAST(2 As Float), -52))
                                             * POWER(
                                                   CAST(2 As Float)
                                               , ((CAST(CONVERT(VARBINARY(8000), REVERSE(hex_Value)) As BIGINT)
                                                   & 0x7ff0000000000000) / EXP(52 * LOG(2)) - 1023))), 53
                                       , LEN(hex_Value))))                                                                --- FLOAT
                         When system_type_id = 59 Then
                             LEFT(LTRIM(
                                      STR(
                                          CAST(SIGN(CAST(CONVERT(VARBINARY(8000), REVERSE(hex_Value)) As BIGINT))
                                               * (1.0
                                              + (CAST(CONVERT(VARBINARY(8000), REVERSE(hex_Value)) As BIGINT)
                                                 & 0x007FFFFF) * POWER(CAST(2 As Real), -23))
                                               * POWER(
                                                     CAST(2 As Real)
                                                 , (((CAST(CONVERT(VARBINARY(8000), REVERSE(hex_Value)) As Int))
                                                     & 0x7f800000) / EXP(23 * LOG(2)) - 127)) As Real), 23, 23)), 8)      --Real
                         When system_type_id In (165, 173) Then
                  ( Case When CHARINDEX(
                          0x, CAST('' As Xml).value('xs:hexBinary(sql:column("hex_Value"))', 'VARBINARY(8000)')) = 0 Then
                     '0x' Else '' End) + CAST('' As Xml).value('xs:hexBinary(sql:column("hex_Value"))', 'varchar(max)')   -- BINARY,VARBINARY
                         When system_type_id = 34 Then
                  ( Case When CHARINDEX(
                          0x, CAST('' As Xml).value('xs:hexBinary(sql:column("hex_Value"))', 'VARBINARY(8000)')) = 0 Then
                     '0x' Else '' End) + CAST('' As Xml).value('xs:hexBinary(sql:column("hex_Value"))', 'varchar(max)')   --IMAGE
                         When system_type_id = 36 Then CONVERT(Varchar(Max), CONVERT(UNIQUEIDENTIFIER, hex_Value))        --UNIQUEIDENTIFIER
                         When system_type_id = 231 Then CONVERT(Varchar(Max), CONVERT(sysname, hex_Value))                --SYSNAME
                         When system_type_id = 241 Then CONVERT(Varchar(Max), CONVERT(Xml, hex_Value))                    --XML
                         When system_type_id = 189 Then
                  ( Case When CHARINDEX(
                          0x, CAST('' As Xml).value('xs:hexBinary(sql:column("hex_Value"))', 'VARBINARY(8000)')) = 0 Then
                     '0x' Else '' End) + CAST('' As Xml).value('xs:hexBinary(sql:column("hex_Value"))', 'varchar(max)')   --TIMESTAMP
                         When system_type_id = 98 Then
                  ( Case When CONVERT(Int, SUBSTRING(hex_Value, 1, 1)) = 56 Then
                             CONVERT(
                                 Varchar(Max)
                             , CONVERT(Int, CONVERT(BINARY(4), REVERSE(SUBSTRING(hex_Value, 3, LEN(hex_Value)))))) -- INTEGER
                         When CONVERT(Int, SUBSTRING(hex_Value, 1, 1)) = 108 Then
                             CONVERT(
                                 Varchar(Max)
                               , CONVERT(
                                     Numeric(38, 20)
                                   , CONVERT(VARBINARY(1), SUBSTRING(hex_Value, 3, 1))
                                     + CONVERT(VARBINARY(1), SUBSTRING(hex_Value, 4, 1)) + CONVERT(VARBINARY(1), 0)
                                     + SUBSTRING(hex_Value, 5, LEN(hex_Value))))                                   --- NUMERIC
                         When CONVERT(Int, SUBSTRING(hex_Value, 1, 1)) = 167 Then
                             LTRIM(RTRIM(CONVERT(Varchar(Max), SUBSTRING(hex_Value, 9, LEN(hex_Value)))))          --VARCHAR,CHAR
                         When CONVERT(Int, SUBSTRING(hex_Value, 1, 1)) = 36 Then
                             CONVERT(Varchar(Max), CONVERT(UNIQUEIDENTIFIER, SUBSTRING((hex_Value), 3, 20)))       --UNIQUEIDENTIFIER
                         When CONVERT(Int, SUBSTRING(hex_Value, 1, 1)) = 61 Then
                             CONVERT(
                                 Varchar(Max)
                             , CONVERT(
                               DATETIME, CONVERT(VARBINARY(8000), REVERSE(SUBSTRING(hex_Value, 3, LEN(hex_Value)))))
                             , 100)                                                                                --DATETIME
                         When CONVERT(Int, SUBSTRING(hex_Value, 1, 1)) = 165 Then
                             '0x'
                             + SUBSTRING(
                                   (Case When CHARINDEX(
                                          0x
                                          , CAST('' As Xml).value(
                                                            'xs:hexBinary(sql:column("hex_Value"))', 'VARBINARY(8000)')) = 0 Then
                                     '0x' Else '' End)
                                   + CAST('' As Xml).value('xs:hexBinary(sql:column("hex_Value"))', 'varchar(max)'), 11
                                 , LEN(hex_Value))                                                                 -- BINARY,VARBINARY
                    End) End As FieldValue, Rowlogcontents, [Row ID]
        From        @ColumnNameAndData
        Order By    nullbit

        --Create the column name in the same order to do pivot table.
        Declare @FieldName Varchar(Max)

        Set @FieldName = STUFF(
                         (Select    ',' + CAST(QUOTENAME(name) As Varchar(Max))From sys.syscolumns Where id = OBJECT_ID(
                                                                                                            ''
                                                                                                            + @SchemaName_n_TableName
                                                                                                            + '')For Xml Path(''))
                         , 1, 1, '')

        --Finally did pivot table and get the data back in the same format.
        Set @SQL = N'SELECT ' + @FieldName + N' FROM #temp_Data PIVOT (Min([FieldValue]) FOR FieldName IN ('
                   + @FieldName + N')) AS pvt'

        Exec sys.sp_executesql @SQL
    End Try
    Begin Catch
        Declare @ObjectName NVarchar(126);

        Set @ObjectName = OBJECT_NAME(@@PROCID);

        Exec dbo.SP100_GenerateError @ObjectName;
    End Catch
End

GO

