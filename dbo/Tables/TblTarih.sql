CREATE TABLE [dbo].[TblTarih] (
    [Tarih] DATETIME NULL,
    [Deger] INT      NULL
);


GO

CREATE TRIGGER [dbo].[tr_TblTarih_Insert]
ON [dbo].[TblTarih]
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE T
    SET T.Deger = DATEPART(MONTH, I.Tarih)
    FROM TblTarih T
    INNER JOIN inserted I ON T.Tarih = I.Tarih;
END

GO

