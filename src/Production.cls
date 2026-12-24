Class Demo.FHIR.Production Extends Ens.Production
{
XData ProductionDefinition
{
<Production Name="Demo.FHIR.Production" LogGeneralTraceEvents="false">
  <Item Name="LabFileIn" ClassName="EnsLib.HL7.Service.FileService" PoolSize="1" Enabled="true" Foreground="false" Schedule="">
    <Setting Target="Adapter" Name="FilePath">/tmp/fhir-demo-inbox/</Setting>
    <Setting Target="Adapter" Name="FileSpec">*.hl7</Setting>
    <Setting Target="Host" Name="TargetConfigNames">LabFHIR</Setting>
    <Setting Target="Host" Name="AckMode">Never</Setting>
    <Setting Target="Host" Name="ArchiveIO">1</Setting>
  </Item>
  <Item Name="LabFHIR" ClassName="Demo.FHIR.LabPublisher" PoolSize="1" Enabled="true" Foreground="false" Schedule=""/>
</Production>
}
}
