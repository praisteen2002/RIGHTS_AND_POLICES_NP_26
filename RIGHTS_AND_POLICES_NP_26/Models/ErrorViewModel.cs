namespace Rights_And_Polices.Models
{
    /// <summary>The error page shown outside Development (Program.cs: UseExceptionHandler("/Home/Error")).</summary>
    public class ErrorViewModel
    {
        public string RequestId { get; set; }

        public bool ShowRequestId => !string.IsNullOrEmpty(RequestId);
    }
}
