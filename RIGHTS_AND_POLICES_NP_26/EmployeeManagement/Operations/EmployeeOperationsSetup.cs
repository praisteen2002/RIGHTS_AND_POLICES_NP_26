#nullable enable
using System.Text;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Services;
using Employee_Management.Operations.Services.Interfaces;
using Employee_Management.Operations.Validators;

namespace Employee_Management.Operations;

/// <summary>
/// Employee Bulk Upload, Employee Update and Transfer Employee (ported from ProfileCreationRBT): /EmployeeOperations/BulkUpload, /Update and
/// /Transfer. Excel reading, validation, preview, upload sessions and payloads run here; every read and write goes to the CBT service
/// (api/user/employee-operations/manage) with the user's CBT token, through <see cref="CbtEmployeeOperationsClient"/>.
/// Settings: appsettings.json "BulkUpload".
/// </summary>
public static class EmployeeOperationsSetup
{
    public static IServiceCollection AddEmployeeOperations(this IServiceCollection services, IConfiguration configuration)
    {
        // Legacy .xls (BIFF) workbooks need the code-page encodings.
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);

        services.AddOptions<UploadOptions>().Bind(configuration.GetSection(UploadOptions.SectionName)).ValidateDataAnnotations().ValidateOnStart();
        services.AddMemoryCache();
        services.AddHttpContextAccessor();

        services.AddSingleton<CbtEmployeeOperationsClient>();
        services.AddScoped<IUserContextService, UserContextService>();
        services.AddScoped<ICorporateService, CorporateService>();
        services.AddSingleton<IExcelReaderService, ExcelReaderService>();
        services.AddSingleton<IExcelTemplateService, ExcelTemplateService>();
        services.AddSingleton<IRecordValidator, EmployeeValidator>();
        services.AddSingleton<IRecordValidator, HierarchyValidator>();
        services.AddSingleton<IRecordValidator, ProductApproverValidator>();
        services.AddSingleton<IRecordValidator, HierarchyApproverValidator>();
        services.AddSingleton<IRecordValidator, HierarchyMasterValidator>();
        services.AddSingleton<IRecordValidator, TransferValidator>();
        services.AddSingleton<IRecordValidator, EmployeeStatusValidator>();
        services.AddSingleton<IEmployeeValidationService, EmployeeValidationService>();
        services.AddSingleton<IUploadSessionStore, UploadSessionStore>();
        services.AddScoped<EmployeeBulkUploadService>();
        services.AddScoped<UploadSubmissionService>();
        return services;
    }
}
